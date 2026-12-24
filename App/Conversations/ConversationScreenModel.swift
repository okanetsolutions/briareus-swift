// One conversation's state, as the Mac's ConversationModel (screen_conversation.c): the transcript read a little at a
// time after the saved part, the session's latest record, and the writes on it, one at a time, a write whose outcome is
// unknown blocking the next until the conversation is read again.
import Combine
import SwiftUI

/// What is typed, kept apart from the conversation so a keystroke does not lay the transcript out again.
@MainActor
final class ComposerDraft: ObservableObject {
    @Published var text = ""
    var trimmedEmpty: Bool { text.cTrimmed.isEmpty }
}

/// Text typed into a conversation that was left for a screen pushed over it, until it comes back.
@MainActor
enum ConversationDrafts { static var text: [String: String] = [:] }

@MainActor
final class ConversationScreenModel: ObservableObject {
    let id: String
    let initial: Session
    @Published private(set) var snapshot: Session?
    var session: Session { snapshot ?? initial }

    private(set) var transcript = Transcript()
    private var presentation = TranscriptBlockBuilder()
    var blocks: TranscriptRows { presentation.blocks }
    @Published private(set) var loaded = false
    @Published private(set) var busy = false
    @Published private(set) var loading = false
    @Published private(set) var uncertain = false
    @Published private(set) var error: String?
    @Published private(set) var writeError: String?
    /// Set once the conversation was deleted from here: the screen goes back, or says so where there is nothing to go
    /// back to.
    @Published private(set) var deleted = false
    /// Tool and preparation blocks opened, by their first event's sequence.
    @Published var expanded: Set<Int> = []
    /// Bumped to scroll the transcript to its end.
    @Published private(set) var scrollToEnd = 0
    /// A dialog is up: polling waits, so the record does not change under it.
    var paused = false

    private var restored = false, unsaved = false, retimed = false, pendingFull = false
    /// Each write's start and end, which tell a read begun before one from a read that says how it went.
    private var writes = WriteMarks()

    let draft = ComposerDraft()
    let files = ComposerFiles(call: "message")
    let voice = PhoneVoiceNote()
    /// Whether a message can go depends on the files too.
    private var filesChanged: AnyCancellable?

    init(id: String, initial: JSON?) {
        self.id = id
        self.initial = initial.flatMap(Session.init) ?? Session(raw: ["id": .string(id), "status": ""])
        draft.text = ConversationDrafts.text[id] ?? ""
        voice.onText = { [weak self] text in
            guard let self else { return }
            draft.text = appendDictation(draft.text, text)
        }
        filesChanged = files.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }
    }

    private var cacheKey: String { "transcript:\(id)" }
    var repo: String? { session.repo ?? initial.repo }
    var canMessage: Bool { Store.shared.supports("message") && session.status != "closed" }
    /// Nothing is in flight and no earlier write left its outcome unknown.
    var can: Bool { !busy && !uncertain }

    // MARK: Reading

    /// Reads what happened since the cursor, or the whole transcript; a read already under way keeps a full one for after.
    @discardableResult
    func refresh(full requested: Bool) async -> APIError? {
        if loading { if requested { pendingFull = true }; return nil }
        loading = true
        var full = requested
        if !restored {
            // Saved events show at once and move the cursor, so only what happened since is downloaded.
            restored = true
            let saved = await Store.shared.cache.readLines(cacheKey)
            if !saved.isEmpty { append(.array(saved)) }
        }
        // A transcript saved before messages showed their time has none; it is read again once to get them.
        if !retimed && transcriptNeedsRetime(transcript.events) { full = true }
        retimed = true
        var failed: APIError?
        do {
            let answer = try await Store.shared.call("session", ["sessionId": .string(id), "since": JSON(full ? 0 : transcript.cursor)])
            loading = false
            if let next = Session(answer["session"]), next != snapshot { snapshot = next }
            let events = answer["events"]
            append(events, full: full)
            error = nil; loaded = true
            let cache = Store.shared.cache
            if full || unsaved { unsaved = !cache.replace(transcript.json.items, cacheKey) }
            else if events.count > 0 { unsaved = !cache.append(events.items, cacheKey) }
        } catch {
            loading = false
            if error.isCancellation { return APIError(.cancelled) }
            self.error = errorText(error); loaded = true
            failed = error as? APIError ?? APIError(.network, message: errorText(error))
        }
        if pendingFull { pendingFull = false; Task { await self.refresh(full: true) } }
        return failed
    }
    /// Publish before mutating our own buffers; publishing the transcript value would copy all its history per line.
    private func append(_ events: JSON, full: Bool = false) {
        objectWillChange.send()
        if full { transcript = Transcript(); presentation = TranscriptBlockBuilder() }
        let changed = transcript.append(events)
        presentation.update(transcript.events, changed: changed)
    }

    /// Whether the session's event stream is flowing, so polling only checks in now and then.
    @Published private(set) var live = false

    /// Follows the session's event stream while the screen is up and the app in front, as the Mac does: each transcript
    /// line lands as it is written, and the record on each change. It opens after the lines already read, so a stream
    /// that dropped, or closed while the app was in the background, picks up where it stopped.
    func follow() async {
        guard Store.shared.supports("session_events") else { return }
        await followLive("session_events", { ["sessionId": .string(id), "since": JSON(transcript.cursor)] },
                         ready: { loaded && !deleted },
                         live: { [weak self] in self?.live = $0 }) { [weak self] event, data in self?.applyLive(event, data) }
        live = false
    }
    private func applyLive(_ event: String, _ data: JSON) {
        switch ConversationEvent(event, data) {
        case .record(let next)?:
            if next != snapshot { snapshot = next }
        case .line(let line)?:
            // A line already held (read by a poll meanwhile) adds nothing.
            let before = transcript.events.count
            append(.array([line]))
            guard transcript.events.count != before else { return }
            if !unsaved { unsaved = !Store.shared.cache.append([line], cacheKey) }
        case nil: return
        }
    }

    /// Polls while the screen is up: often while the agent works, less once it waits, rarely once closed, with
    /// the Mac app's backoff; every 30 seconds while the event stream brings the lines; never while a write or a dialog
    /// is under way, or while offline. A poor link stretches the waits, and one coming back ends them.
    func run() async {
        var failures = 0
        let link = Store.shared.link
        while !Task.isCancelled {
            if await untilActive() { failures = 0 }
            if Task.isCancelled { return }
            var failed: APIError?
            if !busy && !paused && !loading && !deleted { failed = await refresh(full: false) }
            if Task.isCancelled || failed?.unauthorized == true { return }
            if let failed, failed.kind != .cancelled { failures += 1 } else { failures = 0 }
            let base = link.pollInterval(live ? 30 : conversationPollInterval(session))
            let delay = pollDelay(base: base, failures: failures, retryAfter: failed?.retryAfter)
            if await link.pause(delay, atLeast: failed?.retryAfter ?? 0) { failures = 0 }
        }
    }

    /// The screen went away, or a screen was pushed over it: the draft is kept for its return, a voice note is dropped.
    func hidden() {
        voice.drop()
        let text = draft.text
        ConversationDrafts.text[id] = text.isEmpty ? nil : text
    }

    // MARK: Writing

    func mutate(_ name: String, _ extra: JSON = [:]) {
        if busy || uncertain { return }
        busy = true; writeError = nil; writes.begin()
        var args: JSON = ["sessionId": .string(id)]
        args.merge(extra)
        Task {
            do {
                guard confirmsWrite(name, session: id, try await Store.shared.call(name, args)) else { throw APIError(.nonJSON) }
            } catch {
                busy = false; writes.end()
                if error.isCancellation { return }
                writeError = errorText(error)
                // A refusal changed nothing; anything else may have.
                if !((error as? APIError)?.isRefusal ?? false) { uncertain = true }
                return
            }
            busy = false; writes.end()
            let feed = repo.map { Store.shared.feed($0) }
            switch name {
            case "message":
                if draft.text == args["text"].string {
                    draft.text = ""
                    ConversationDrafts.text[id] = nil
                }
                scrollToEnd += 1
                // The files that went with it; one attached since stays for the next message.
                files.sent(args["attachments"].isNull ? nil : args["attachments"])
            case "delete":
                // The list drops the row now instead of at its next poll; the transcript goes with it.
                Store.shared.cache.remove(cacheKey)
                ConversationDrafts.text[id] = nil
                feed?.drop(id)
                deleted = true
                return
            default: break
            }
            if let feed { Task { try? await feed.loadSessions(fresh: true) } }
            // A Clear or a compaction hides lines already on screen, so the transcript is read again whole.
            await refresh(full: name == "clear" || name == "compact")
        }
    }

    func send() {
        guard can, !draft.trimmedEmpty, canMessage, !files.uploading else { return }
        var extra: JSON = ["text": .string(draft.text)]
        if let ids = files.ids { extra["attachments"] = ids }
        mutate("message", extra)
    }

    /// Everything again, as the user asked. Only such a read, once it succeeds, lifts the block an uncertain write left:
    /// one begun before the write, or that failed, says nothing about it.
    func reload() async {
        // A cancelled task no longer sleeps: it leaves rather than spin here while the read it waits for needs the thread.
        while loading { do { try await Task.sleep(for: .milliseconds(50)) } catch { return } }
        let mark = writes.mark
        guard await refresh(full: true) == nil, writes.holds(mark) else { return }
        uncertain = false; writeError = nil
    }
    func refreshOutcome() { Task { await reload() } }

    func toggle(_ seq: Int) {
        if expanded.contains(seq) { expanded.remove(seq) } else { expanded.insert(seq) }
    }
}

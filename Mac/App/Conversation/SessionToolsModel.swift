// The state behind a conversation's Tools (SessionToolsScreen.swift): a side question, the alarms that wake its session
// later, a file published from this Mac and the pull request attached by hand. Bodies and wording are Core's
// (SessionToolsLogic.swift).
import AppKit
import Combine

@MainActor
final class SessionToolsModel: ObservableObject {
    /// The session as it was opened, then as the server answers it once a pull request is attached.
    @Published private(set) var session: Session

    @Published private(set) var alarms: [SessionAlarm]?
    @Published private(set) var alarmsError: String?
    @Published var draft = AlarmDraft(date: SessionToolsModel.nextHour)
    /// An alarm being saved ("new") or cancelled (its id).
    @Published private(set) var savingAlarm: String?
    /// A save whose outcome is unknown: the list is read again before another is sent.
    @Published private(set) var alarmsUncertain = false
    /// Each alarm write's start and end: a read of the list that one of them overtook may predate it.
    private var writes = WriteMarks()

    /// Published from here since the screen opened, newest first.
    @Published private(set) var published: [PublishedFile] = []
    @Published private(set) var publishing: String?
    @Published private(set) var publishError: String?

    @Published var question = ""
    @Published private(set) var asking = false
    @Published private(set) var answer: SideAnswer?
    @Published private(set) var askError: String?

    @Published var pull = ""
    @Published private(set) var linking = false
    @Published private(set) var linkMessage: (text: String, ok: Bool)?

    init(session: Session) { self.session = session }

    static var offered: Bool { ["side_question", "session_alarms", "publish_file", "link_pr"].contains { Store.shared.supports($0) } }
    /// A closed session answers nothing.
    var asks: Bool { Store.shared.supports("side_question") && !session.isClosed }
    var readsAlarms: Bool { Store.shared.supports("session_alarms") }
    /// The server keeps alarms only for a session that is still open.
    var addsAlarms: Bool { Store.shared.supports("create_session_alarm") && !session.isClosed }
    var cancelsAlarms: Bool { Store.shared.supports("delete_session_alarm") }
    var publishes: Bool { Store.shared.supports("publish_file") }
    var links: Bool { Store.shared.supports("link_pr") }

    private var arguments: JSON { ["sessionId": .string(session.id)] }
    private static var nextHour: Date {
        Calendar.current.nextDate(after: Date(), matching: DateComponents(minute: 0), matchingPolicy: .nextTime) ?? Date()
    }

    // MARK: Side question

    var canAsk: Bool { !asking && !question.cTrimmed.isEmpty }
    /// Waits for the answer. Both halves are in the transcript too, so one lost on the way is read there, not asked again.
    func ask() {
        guard canAsk else { return }
        asking = true; answer = nil; askError = nil
        var args = arguments
        args["text"] = .string(question.cTrimmed)
        Task {
            defer { asking = false }
            switch await boardCall("side_question", args, timeout: SideAnswer.timeout) {
            case .success(let said):
                answer = SideAnswer(said)
                if answer == nil { askError = APIError(.nonJSON).description } else { question = "" }
            case .failure(let e):
                guard e.kind != .cancelled else { return }
                askError = e.isRefusal ? e.description : "\(e.description) The answer may still reach the conversation; look there before asking again."
            }
        }
    }

    // MARK: Alarms

    func loadAlarms() async {
        guard readsAlarms else { return }
        let mark = writes.mark
        switch await boardCall("session_alarms", arguments) {
        case .success(let answer):
            // One that a write overtook is shown only for want of another, and settles nothing.
            guard writes.holds(mark) else { alarms = alarms ?? SessionAlarm.parse(answer); return }
            alarms = SessionAlarm.parse(answer)
            alarmsError = alarms == nil ? unexpectedResponse : nil
            alarmsUncertain = false
        case .failure(let e): if e.kind != .cancelled { alarmsError = e.description }
        }
    }
    var canAddAlarm: Bool { savingAlarm == nil && !alarmsUncertain && draft.canSave() }
    func addAlarm() {
        guard canAddAlarm else { return }
        writeAlarm("new", "create_session_alarm", draft.arguments(session: session.id)) { [weak self] in
            self?.draft = AlarmDraft(date: Self.nextHour)
        }
    }
    func cancel(_ alarm: SessionAlarm) {
        guard savingAlarm == nil, Dialogs.confirm("Cancel this alarm?", "\u{201C}\(alarm.prompt)\u{201D} will no longer wake the session.",
                                                  continueLabel: "Cancel alarm", destructive: true) else { return }
        var args = arguments
        args["alarmId"] = .string(alarm.id)
        writeAlarm(alarm.id, "delete_session_alarm", args) {}
    }
    /// One write, then the list as the server has it. An outcome that is not known holds the next alarm until that read.
    private func writeAlarm(_ key: String, _ call: String, _ args: JSON, done: @escaping @MainActor () -> Void) {
        savingAlarm = key; alarmsError = nil
        writes.begin()
        Task {
            defer { savingAlarm = nil }
            let saved = await boardCall(call, args)
            writes.end()
            switch saved {
            case .success:
                done()
                await loadAlarms()
            case .failure(let e):
                guard e.kind != .cancelled else { return }
                if !e.isRefusal { alarmsUncertain = true }
                alarmsError = e.isRefusal ? e.description : "\(e.description) The change may have been saved; read the alarms again before repeating it."
            }
        }
    }

    // MARK: Publishing

    /// Asks for a file and publishes it; whoever holds the link downloads it, which the dialog says first.
    func publishFile() {
        guard publishing == nil else { return }
        let panel = NSOpenPanel()
        panel.title = "Publish a file"
        panel.message = "Anyone with the link can download the file without signing in."
        panel.prompt = "Publish"
        panel.canChooseDirectories = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        publishing = url.lastPathComponent; publishError = nil
        Task {
            defer { publishing = nil }
            let checked = await Task.detached(priority: .userInitiated) { checkAttachmentFiles([url]) }.value
            guard let file = checked.files.first else { publishError = checked.error; return }
            let read = await loadAttachmentFile(file)
            guard let (name, bytes) = read.files.first else { publishError = read.error; return }
            do { published.insert(try await Store.shared.publish(session: session.id, name: name, bytes: bytes), at: 0) }
            catch { if !error.isCancellation { publishError = errorText(error) } }
        }
    }

    // MARK: Pull request

    var canLink: Bool { !linking && linkedPullReference(pull) != nil }
    func link() {
        guard canLink, let reference = linkedPullReference(pull) else { return }
        linking = true; linkMessage = nil
        var args = arguments
        args["pr"] = .string(reference)
        Task {
            defer { linking = false }
            switch await boardCall("link_pr", args) {
            case .success(let answer):
                if let now = Session(answer["session"]), now.id == session.id { session = now }
                pull = ""
                linkMessage = ("The pull request is attached to this session.", true)
                post(.sessionsChanged, session.repo.map { ["repo": $0] } ?? [:])
            case .failure(let e): if e.kind != .cancelled { linkMessage = (e.description, false) }
            }
        }
    }
}

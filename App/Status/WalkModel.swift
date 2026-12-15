// A single GPT-Live conversation for the walk. Only scoped session reads continue with the screen locked.
import AVFoundation
import Combine

@MainActor
final class WalkModel: ObservableObject {
    static let shared = WalkModel()
    @Published private(set) var phase = WalkPhase.idle
    @Published private(set) var announcement = ""
    @Published private(set) var error: String?

    private let store = Store.shared
    private var walk = SessionWalk()
    private var audio: WalkAudio?
    private var call: Task<Void, Never>?
    private var updates: Task<Void, Never>?
    private var summary: Task<Void, Never>?
    private var lookup: Task<Void, Never>?
    private var deadline: Task<Void, Never>?
    private var speech: Task<Void, Never>?
    private var observers = Set<AnyCancellable>()
    private var lastSpeech: ContinuousClock.Instant?
    private var handled = Set<String>()
    private var caption = ""

    private init() {}

    func start() {
        guard phase == .idle, store.canManage, store.supports("live_voice"), store.supports("sessions") else { return }
        error = nil
        guard !CarScreen.connected,
              !AVAudioSession.sharedInstance().currentRoute.outputs.contains(where: { $0.portType == .carAudio }) else {
            error = "Desconecta CarPlay antes de iniciar el paseo."
            return
        }
        phase = .starting
        observeInterruptions()
        let audio = WalkAudio()
        self.audio = audio
        call = Task {
            do {
                let stream = try await audio.open()
                try Task.checkCancellation()
                deadline = Task {
                    try? await Task.sleep(for: .seconds(20))
                    if !Task.isCancelled { stop(reason: "GPT-Live no respondió.") }
                }
                for try await event in stream {
                    try Task.checkCancellation()
                    receive(event, audio: audio)
                }
                if !Task.isCancelled { stop(reason: phase == .ending ? nil : WalkAudio.Failure.dropped.rawValue) }
            } catch {
                if !Task.isCancelled { stop(reason: errorText(error)) }
            }
        }
    }

    private func observeInterruptions() {
        store.$client.dropFirst().sink { [weak self] _ in self?.stop() }.store(in: &observers)
        let notifications = NotificationCenter.default
        let session = AVAudioSession.sharedInstance()
        notifications.publisher(for: AVAudioSession.routeChangeNotification, object: session)
            .merge(with: notifications.publisher(for: AVAudioSession.interruptionNotification, object: session)
                .filter { ($0.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt) == AVAudioSession.InterruptionType.began.rawValue })
            .merge(with: notifications.publisher(for: AVAudioSession.mediaServicesWereResetNotification))
            .receive(on: DispatchQueue.main)
            .sink { [weak self] notification in
                if notification.name == AVAudioSession.routeChangeNotification {
                    if session.currentRoute.outputs.contains(where: { $0.portType == .carAudio }) {
                        self?.stop(reason: "Paseo detenido al conectar CarPlay.")
                        return
                    }
                    guard (notification.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt) ==
                            AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue else { return }
                }
                self?.stop(reason: "Paseo detenido por una interrupción o un cambio de audio.")
            }.store(in: &observers)
    }

    private func receive(_ event: JSON, audio: WalkAudio) {
        let type = event["type"].string
        if type == "session.closed" { stop(reason: phase == .ending ? nil : WalkAudio.Failure.dropped.rawValue); return }
        guard phase != .ending else { return }
        if type == "error" { stop(reason: "GPT-Live no pudo completar la llamada."); return }
        if phase == .starting {
            guard type == "session.started" else { return }
            deadline?.cancel()
            phase = .listening
            updates = Task { await follow() }
            return
        }
        if type == "session.input_transcript.delta" { lastSpeech = .now }
        if type == "session.output_transcript.delta", let delta = event["delta"].string {
            showCaption(delta)
        }
        guard let tool = WalkToolCall(event), handled.insert(tool.id).inserted else { return }
        if tool.action == .end { end(); return }
        guard lookup == nil else { return }
        let expires = ContinuousClock.now.advanced(by: .seconds(8))
        lookup = Task {
            let failed: JSON = ["error": "Cannot verify current session information. Do not infer progress."]
            let result: JSON
            do {
                result = try await withThrowingTaskGroup(of: JSON.self) { group in
                    group.addTask { try await self.resolve(tool.action) }
                    group.addTask {
                        try await Task.sleep(until: expires)
                        return failed
                    }
                    defer { group.cancelAll() }
                    return try await group.next() ?? failed
                }
            } catch { result = failed }
            guard !Task.isCancelled, self.audio === audio, phase != .ending else { return }
            lookup = nil
            do {
                for message in tool.response(result) { try audio.send(message) }
            } catch { stop(reason: errorText(error)) }
        }
    }

    /// Live sends fragments without a turn boundary. Keep a short caption only for this screen.
    private func showCaption(_ delta: String) {
        if phase != .speaking { caption = "" }
        phase = .speaking
        caption = String((caption + delta).suffix(320))
        announcement = caption
        lastSpeech = .now
        speech?.cancel()
        speech = Task {
            try? await Task.sleep(for: .seconds(1.5))
            if !Task.isCancelled { phase = .listening }
        }
    }

    private func sessions() async throws -> [Session] {
        let answer = try await store.call("sessions")
        try Task.checkCancellation()
        guard let list = Session.parseList(listOf(answer, "sessions")) else { throw APIError(.nonJSON) }
        return list
    }

    private func resolve(_ action: WalkToolCall.Action) async throws -> JSON {
        guard action != .invalid, action != .end else { return ["error": "Unknown tool or arguments"] }
        let list = try await sessions()
        let current = WalkSessions(list, projects: ProjectsModel.shared.projects)
        switch action {
        case .list(let query, let state, let offset):
            return current.list(query: query, state: state, offset: offset)
        case .progress(let id):
            guard current.rows.contains(where: { $0.id == id }) else { return ["error": "Session unavailable"] }
            var detail = JSON.null
            if store.supports("session") {
                detail = try await store.call("session", ["sessionId": .string(id)])
            }
            return current.progress(id, detail: detail)
        default: return ["error": "Invalid tool"]
        }
    }

    private func follow() async {
        await store.link.poll(every: { 30 }, immediately: true, stopOnUnauthorized: true, untilReady: {
            if self.store.link.current.pausesReads { self.unavailable() }
            return await self.store.link.untilReachable()
        }) {
            await reading { try await self.refresh(requested: false) }
        }
    }

    func requestOverview() {
        guard phase == .listening, summary == nil else { return }
        summary = Task {
            try? await refresh(requested: true)
            if !Task.isCancelled { summary = nil }
        }
    }

    private func refresh(requested: Bool) async throws {
        do {
            let list = try await sessions()
            // Don't queue announcements over a conversation. The next comparison retains the unsaid changes.
            guard requested || phase.mayAnnounce(after: lastSpeech, now: .now) || walk.needsOverview else { return }
            if let report = walk.update(list, projects: ProjectsModel.shared.projects, requested: requested) {
                announce(report)
            }
        } catch {
            if !Task.isCancelled { unavailable() }
            throw error
        }
    }

    private func unavailable() {
        if let report = walk.lostConnection() { announce(report) }
    }

    private func announce(_ text: String) {
        guard phase == .listening || phase == .speaking else { return }
        do { try audio?.send(WalkToolCall.commentary(text)) }
        catch { stop(reason: errorText(error)) }
    }

    /// Mute immediately, then give GPT-Live time to acknowledge session.close before tearing down the peer.
    func end() {
        guard phase != .idle, phase != .ending else { return }
        guard phase != .starting else { stop(); return }
        phase = .ending
        updates?.cancel(); summary?.cancel(); lookup?.cancel(); speech?.cancel()
        do { try audio?.requestEnd() } catch { stop(); return }
        deadline = Task {
            try? await Task.sleep(for: .seconds(3))
            if !Task.isCancelled { stop() }
        }
    }

    func stop(reason: String? = nil) {
        guard phase != .idle else { return }
        call?.cancel(); call = nil
        deadline?.cancel(); deadline = nil
        updates?.cancel(); updates = nil
        summary?.cancel(); summary = nil
        lookup?.cancel(); lookup = nil
        speech?.cancel(); speech = nil
        observers.removeAll()
        if phase != .ending { try? audio?.requestEnd() }
        audio?.close(); audio = nil
        lastSpeech = nil
        walk = SessionWalk()
        announcement = ""; caption = ""; handled = []
        error = reason
        phase = .idle
    }
}

// One walk on the phone. Only the sessions read continues with the screen locked, independently of the UI feeds.
import Combine
import Foundation

@MainActor
final class WalkModel: ObservableObject {
    static let shared = WalkModel()
    @Published private(set) var phase = WalkPhase.idle
    @Published private(set) var announcement = ""
    @Published private(set) var error: String?

    private var walk = SessionWalk()
    private var audio: WalkAudio?
    private var lastSpeech: ContinuousClock.Instant?
    private var work: Task<Void, Never>?
    private var signOut: AnyCancellable?
    private let store = Store.shared

    private init() {}

    func start() {
        guard phase == .idle, store.supports("sessions") else { return }
        error = nil
        guard !CarScreen.connected else { error = "Desconecta CarPlay antes de iniciar el paseo."; return }
        phase = .starting
        signOut = store.$client.dropFirst().sink { [weak self] _ in self?.stop() }
        let audio = WalkAudio()
        self.audio = audio
        audio.command = { [weak self] in self?.respond($0) }
        audio.interrupted = { [weak self] in self?.stop(reason: $0) }
        audio.finishedSpeaking = { [weak self] in
            guard let self else { return }
            if self.phase == .ending { self.stop() }
            else {
                self.lastSpeech = .now
                self.phase = .listening
            }
        }
        work = Task {
            do { try await audio.start() }
            catch {
                if !Task.isCancelled { stop(reason: error.localizedDescription) }
                return
            }
            guard !Task.isCancelled else { return }
            phase = .listening
            await store.link.poll(every: { 30 }, immediately: true, stopOnUnauthorized: true, untilReady: {
                guard await self.waitForCommandWindow() else { return false }
                if self.store.link.current.pausesReads { self.unavailable() }
                return await self.store.link.untilReachable()
            }) {
                await reading { try await self.refresh() }
            }
        }
    }

    /// Keep only one poll in flight. A command can also arrive while the request is out.
    private func waitForCommandWindow() async -> Bool {
        while !Task.isCancelled && !phase.mayAnnounce(after: lastSpeech, now: .now) {
            try? await Task.sleep(for: .milliseconds(250))
        }
        return !Task.isCancelled
    }

    private func refresh() async throws {
        guard await waitForCommandWindow() else { return }
        do {
            let answer = try await store.call("sessions")
            guard await waitForCommandWindow() else { return }
            guard let list = Session.parseList(listOf(answer, "sessions")) else { throw APIError(.nonJSON) }
            if let report = walk.update(list, projects: ProjectsModel.shared.projects) { speak(report) }
        } catch {
            if await waitForCommandWindow() { unavailable() }
            throw error
        }
    }

    private func unavailable() {
        if let message = walk.lostConnection() { speak(message) }
    }

    func respond(_ command: WalkCommand) {
        guard phase == .listening else { return }
        let response = walk.reply(command)
        if command == .stop {
            work?.cancel()
            phase = .ending
            audio?.say(response)
            announcement = response
        } else { speak(response) }
    }

    private func speak(_ text: String) {
        guard phase == .listening else { return }
        phase = .speaking
        announcement = text
        audio?.say(text)
    }

    func stop(reason: String? = nil) {
        guard phase != .idle else { return }
        work?.cancel(); work = nil
        signOut = nil
        audio?.stop(); audio = nil
        lastSpeech = nil
        walk = SessionWalk()
        announcement = ""
        error = reason
        phase = .idle
    }
}

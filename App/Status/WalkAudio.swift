// The walk's audio session. Listen only for on-device commands, never feed our own announcements into Speech.
import AVFoundation
import Speech
import Combine

/// The audio render thread supplies buffers while the main actor swaps recognition requests between utterances.
private final class WalkInput: @unchecked Sendable {
    private let lock = NSLock()
    private var request: SFSpeechAudioBufferRecognitionRequest?

    func use(_ next: SFSpeechAudioBufferRecognitionRequest?) {
        lock.lock()
        request = next
        lock.unlock()
    }

    func append(_ buffer: AVAudioPCMBuffer) {
        lock.lock()
        defer { lock.unlock() }
        request?.append(buffer)
    }
}

@MainActor
final class WalkAudio: NSObject, AVSpeechSynthesizerDelegate {
    enum Failure: String, LocalizedError {
        case permissions = "Permite el micrófono y el reconocimiento de voz en Ajustes para iniciar el paseo."
        case recognition = "El reconocimiento de voz en español sin conexión no está disponible en este iPhone."
        case input = "No se pudo activar el micrófono. Revisa la conexión de los auriculares."
        var errorDescription: String? { rawValue }
    }

    var command: (WalkCommand) -> Void = { _ in }
    var interrupted: (String) -> Void = { _ in }
    var finishedSpeaking: () -> Void = {}

    private let engine = AVAudioEngine()
    private let input = WalkInput()
    private let speaker = AVSpeechSynthesizer()
    private var recognizer: SFSpeechRecognizer?
    private var recognition: SFSpeechRecognitionTask?
    private var restart: Task<Void, Never>?
    private var pending: Task<Void, Never>?
    private var revision = 0
    private var quickFailures = 0
    private var installed = false
    private var active = false
    private var lastUtterance: AVSpeechUtterance?
    private var observers = Set<AnyCancellable>()

    func start() async throws {
        guard await AVAudioApplication.requestRecordPermission() else { throw Failure.permissions }
        try Task.checkCancellation()
        let allowed = await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { continuation.resume(returning: $0 == .authorized) }
        }
        try Task.checkCancellation()
        guard allowed else { throw Failure.permissions }
        recognizer = ["es-ES", "es-MX", "es-US"].lazy.compactMap { SFSpeechRecognizer(locale: Locale(identifier: $0)) }
            .first { $0.isAvailable && $0.supportsOnDeviceRecognition }
        guard recognizer != nil else { throw Failure.recognition }

        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playAndRecord, mode: .default, options: [.allowBluetooth, .allowBluetoothA2DP])
        try session.setActive(true)
        active = true
        // Only move the phone's own earpiece to speaker. Plugging in headphones supersedes this temporary override.
        if session.currentRoute.outputs.first?.portType == .builtInReceiver {
            try session.overrideOutputAudioPort(.speaker)
        }
        speaker.delegate = self
        speaker.usesApplicationAudioSession = true
        let node = engine.inputNode
        let format = node.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { throw Failure.input }
        node.installTap(onBus: 0, bufferSize: 1024, format: nil, block: Self.tap(input))
        installed = true
        try engine.start()
        observeAudio(session)
        listen()
    }

    /// The tap runs on an audio thread, outside the model's main actor.
    nonisolated private static func tap(_ input: WalkInput) -> AVAudioNodeTapBlock {
        { buffer, _ in input.append(buffer) }
    }

    private func observeAudio(_ session: AVAudioSession) {
        let notifications = NotificationCenter.default
        notifications.publisher(for: AVAudioSession.routeChangeNotification, object: session)
            .filter { ($0.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt) == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue }
            .merge(with: notifications.publisher(for: AVAudioSession.interruptionNotification, object: session)
                .filter { ($0.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt) == AVAudioSession.InterruptionType.began.rawValue })
            .merge(with: notifications.publisher(for: AVAudioSession.mediaServicesWereResetNotification))
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.interrupted("Paseo detenido por una interrupción o un cambio de audio.")
            }.store(in: &observers)
    }

    func stop() {
        observers.removeAll()
        cancelRecognition()
        lastUtterance = nil
        speaker.delegate = nil
        speaker.stopSpeaking(at: .immediate)
        engine.stop()
        if installed { engine.inputNode.removeTap(onBus: 0); installed = false }
        if active { try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation) }
        active = false
        recognizer = nil
    }

    func say(_ text: String) {
        cancelRecognition()
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = AVSpeechSynthesisVoice(language: "es-ES")
        lastUtterance = utterance
        speaker.speak(utterance)
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        let id = ObjectIdentifier(utterance)
        Task { @MainActor in
            guard let lastUtterance, ObjectIdentifier(lastUtterance) == id else { return }
            self.lastUtterance = nil
            finishedSpeaking()
            if active { listen() }
        }
    }

    private func cancelRecognition() {
        revision += 1
        restart?.cancel(); restart = nil
        pending?.cancel(); pending = nil
        input.use(nil)
        recognition?.cancel(); recognition = nil
    }

    private func listen() {
        cancelRecognition()
        guard let recognizer, recognizer.supportsOnDeviceRecognition, engine.isRunning else {
            interrupted(Failure.recognition.rawValue)
            return
        }
        let mine = revision
        let began = Date()
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.requiresOnDeviceRecognition = true
        request.shouldReportPartialResults = true
        request.taskHint = .search
        request.contextualStrings = ["Cómo vamos", "Quién me necesita", "En marcha", "Terminar paseo"]
        input.use(request)
        recognition = recognizer.recognitionTask(with: request) { [weak self] result, error in
            let words = result?.bestTranscription.formattedString
            let ended = result?.isFinal == true || error != nil
            Task { @MainActor in
                guard let self, self.revision == mine else { return }
                self.heard(words, ended: ended, began: began)
            }
        }
        // Speech tasks are finite. Rotate the request without closing the microphone behind a locked screen.
        restartAfter(50)
    }

    private func heard(_ words: String?, ended: Bool, began: Date) {
        if let words {
            pending?.cancel()
            if let match = WalkCommand(words) {
                pending = Task {
                    if !ended { try? await Task.sleep(for: .milliseconds(650)) }
                    guard !Task.isCancelled else { return }
                    quickFailures = 0
                    command(match)
                }
            }
        }
        guard ended else { return }
        quickFailures = Date().timeIntervalSince(began) < 2 ? quickFailures + 1 : 0
        if quickFailures >= 3 { interrupted(Failure.recognition.rawValue); return }
        restartAfter(1)
    }

    private func restartAfter(_ seconds: Int) {
        restart?.cancel()
        restart = Task {
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled else { return }
            listen()
        }
    }
}

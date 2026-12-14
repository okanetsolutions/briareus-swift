// GPT-Live audio tracks and events. The main actor owns the call. WebRTC callbacks only share the locked stream.
import AVFoundation
import WebRTC

final class WalkAudio: NSObject, @unchecked Sendable {
    enum Failure: String, LocalizedError {
        case microphone = "Permite el acceso al micrófono en Ajustes."
        case offer = "No se pudo preparar la llamada en este iPhone."
        case answer = "El servidor no pudo iniciar GPT-Live."
        case dropped = "Se perdió la conexión con GPT-Live."
        var errorDescription: String? { rawValue }
    }

    private static let factory: RTCPeerConnectionFactory = {
        RTCInitializeSSL()
        // Respect the selected audio route, including playback-only Bluetooth headphones.
        let audio = RTCAudioSessionConfiguration.webRTC()
        audio.category = AVAudioSession.Category.playAndRecord.rawValue
        audio.mode = AVAudioSession.Mode.voiceChat.rawValue
        audio.categoryOptions = [.allowBluetoothA2DP, headset]
        RTCAudioSessionConfiguration.setWebRTC(audio)
        return RTCPeerConnectionFactory()
    }()
    /// A Bluetooth headset's microphone: named apart from iOS 26's SDK on, which CI's older Xcode does not have.
    private static var headset: AVAudioSession.CategoryOptions {
        #if compiler(>=6.2)
        .allowBluetoothHFP
        #else
        .allowBluetooth
        #endif
    }

    @MainActor private var peer: RTCPeerConnection?
    @MainActor private var channel: RTCDataChannel?
    @MainActor private var microphone: RTCAudioTrack?
    private let lock = NSLock()
    private var events: AsyncThrowingStream<JSON, Error>.Continuation?

    /// Only the SDP crosses the device-token connection. The server owns the OpenAI configuration.
    @MainActor
    func open() async throws -> AsyncThrowingStream<JSON, Error> {
        guard await AVAudioApplication.requestRecordPermission() else { throw Failure.microphone }
        try Task.checkCancellation()
        let (stream, continuation) = AsyncThrowingStream<JSON, Error>.makeStream()
        lock.withLock { events = continuation }

        let config = RTCConfiguration()
        config.sdpSemantics = .unifiedPlan
        config.continualGatheringPolicy = .gatherOnce
        let none = RTCMediaConstraints(mandatoryConstraints: nil, optionalConstraints: nil)
        guard let peer = Self.factory.peerConnection(with: config, constraints: none, delegate: self) else { throw Failure.offer }
        self.peer = peer
        let source = Self.factory.audioSource(with: none)
        let microphone = Self.factory.audioTrack(with: source, trackId: "microphone")
        peer.add(microphone, streamIds: ["microphone"])
        self.microphone = microphone
        guard let channel = peer.dataChannel(forLabel: "oai-events", configuration: RTCDataChannelConfiguration()) else { throw Failure.offer }
        channel.delegate = self
        self.channel = channel

        let receive = RTCMediaConstraints(mandatoryConstraints: ["OfferToReceiveAudio": "true"], optionalConstraints: nil)
        let offer = try await peer.offer(for: receive)
        try await peer.setLocalDescription(offer)
        for _ in 0..<40 {
            if peer.iceGatheringState == .complete { break }
            try await Task.sleep(for: .milliseconds(100))
        }
        try Task.checkCancellation()
        guard let sdp = peer.localDescription?.sdp else { throw Failure.offer }
        let answer = try await Store.shared.call("live_voice", ["sdp": .string(sdp)])
        try Task.checkCancellation()
        guard let remote = answer["sdp"].string, remote.hasPrefix("v=0") else { throw Failure.answer }
        try await peer.setRemoteDescription(RTCSessionDescription(type: .answer, sdp: remote))
        return stream
    }

    @MainActor
    func send(_ event: JSON) throws {
        guard channel?.sendData(RTCDataBuffer(data: event.data, isBinary: false)) == true else { throw Failure.dropped }
    }

    @MainActor
    func requestEnd() throws {
        microphone?.isEnabled = false
        try send(["type": "session.close"])
    }

    @MainActor
    func close() {
        microphone?.isEnabled = false
        channel?.close()
        peer?.close()
        channel = nil; peer = nil; microphone = nil
        finish(nil)
    }

    private func finish(_ error: Error?) {
        lock.withLock { let c = events; events = nil; return c }?.finish(throwing: error)
    }
}

extension WalkAudio: RTCPeerConnectionDelegate {
    func peerConnection(_ peerConnection: RTCPeerConnection, didChange newState: RTCIceGatheringState) {}
    func peerConnection(_ peerConnection: RTCPeerConnection, didChange newState: RTCPeerConnectionState) {
        if newState == .failed || newState == .closed { finish(newState == .failed ? Failure.dropped : nil) }
    }
    func peerConnection(_ peerConnection: RTCPeerConnection, didChange stateChanged: RTCSignalingState) {}
    func peerConnection(_ peerConnection: RTCPeerConnection, didAdd stream: RTCMediaStream) {}
    func peerConnection(_ peerConnection: RTCPeerConnection, didRemove stream: RTCMediaStream) {}
    func peerConnectionShouldNegotiate(_ peerConnection: RTCPeerConnection) {}
    func peerConnection(_ peerConnection: RTCPeerConnection, didChange newState: RTCIceConnectionState) {}
    func peerConnection(_ peerConnection: RTCPeerConnection, didGenerate candidate: RTCIceCandidate) {}
    func peerConnection(_ peerConnection: RTCPeerConnection, didRemove candidates: [RTCIceCandidate]) {}
    func peerConnection(_ peerConnection: RTCPeerConnection, didOpen dataChannel: RTCDataChannel) {}
}

extension WalkAudio: RTCDataChannelDelegate {
    func dataChannelDidChangeState(_ dataChannel: RTCDataChannel) {
        if dataChannel.readyState == .closed { finish(nil) }
    }
    func dataChannel(_ dataChannel: RTCDataChannel, didReceiveMessageWith buffer: RTCDataBuffer) {
        guard let event = JSON.parse(buffer.data) else { return }
        _ = lock.withLock { events }?.yield(event)
    }
}

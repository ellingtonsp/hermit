import AVFoundation
import Foundation
import Synchronization
@preconcurrency import WebRTC

/// AVAudioSession isn't Sendable, but CallKit hands it over on the main thread.
struct AVAudioSessionBox: @unchecked Sendable {
    let value: AVAudioSession
}

/// The WebRTC connection to the voice model. WebRTC calls this object on its own threads, so it
/// isn't main-actor isolated, and it hands everything to the main actor through closures.
final class VoiceLink: NSObject, @unchecked Sendable {
    private static let factory: RTCPeerConnectionFactory = {
        RTCInitializeSSL()
        return RTCPeerConnectionFactory()
    }()

    private var connection: RTCPeerConnection?
    private var channel: RTCDataChannel?
    private var microphone: RTCAudioTrack?
    private var microphoneSource: RTCAudioSource?
    private var gathered: CheckedContinuation<Void, Never>?
    private let lock = NSLock()

    var onEvent: (@Sendable (Data) -> Void)?
    var onOpen: (@Sendable () -> Void)?
    var onLost: (@Sendable () -> Void)?

    /// Creates a WebRTC offer with its network candidates included, ready to send to the Mac.
    func makeOffer() async throws -> String {
        let configuration = RTCConfiguration()
        configuration.sdpSemantics = .unifiedPlan
        let constraints = RTCMediaConstraints(mandatoryConstraints: nil, optionalConstraints: nil)
        guard let peer = Self.factory.peerConnection(with: configuration, constraints: constraints, delegate: self) else {
            throw APIError(status: 0, message: "The call couldn't start")
        }
        connection = peer
        let source = Self.factory.audioSource(with: constraints)
        let track = Self.factory.audioTrack(with: source, trackId: "mic")
        peer.add(track, streamIds: ["hermes"])
        microphone = track
        microphoneSource = source
        let data = peer.dataChannel(forLabel: "oai-events", configuration: RTCDataChannelConfiguration())
        data?.delegate = self
        channel = data

        let offer: RTCSessionDescription = try await withCheckedThrowingContinuation { continuation in
            peer.offer(for: constraints) { description, error in
                if let description {
                    continuation.resume(returning: description)
                } else {
                    continuation.resume(throwing: error ?? APIError(status: 0, message: "The call couldn't start"))
                }
            }
        }
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            peer.setLocalDescription(offer) { error in
                if let error { continuation.resume(throwing: error) } else { continuation.resume() }
            }
        }
        await waitForCandidates()
        return peer.localDescription?.sdp ?? offer.sdp
    }

    private func waitForCandidates() async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            lock.lock()
            let complete = connection?.iceGatheringState == .complete
            if !complete { gathered = continuation }
            lock.unlock()
            if complete {
                continuation.resume()
            } else {
                DispatchQueue.global().asyncAfter(deadline: .now() + 2.5) { [weak self] in self?.finishGathering() }
            }
        }
    }

    private func finishGathering() {
        lock.lock()
        let waiting = gathered
        gathered = nil
        lock.unlock()
        waiting?.resume()
    }

    func accept(answer sdp: String) async throws {
        // Looked up off the main thread, since it can ask the network.
        let reachable = await Task.detached { CallAddresses.widened(sdp, translate: CallAddresses.translated) }.value
        let description = RTCSessionDescription(type: .answer, sdp: reachable)
        guard let connection else { return }
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            connection.setRemoteDescription(description) { error in
                if let error { continuation.resume(throwing: error) } else { continuation.resume() }
            }
        }
    }

    func send(_ event: [String: Any]) {
        guard let channel, channel.readyState == .open,
              let data = try? JSONSerialization.data(withJSONObject: event) else { return }
        channel.sendData(RTCDataBuffer(data: data, isBinary: false))
    }

    /// Live audio levels from 0 to 1, for your mic and the bot's voice. Nil if WebRTC doesn't report one.
    func levels() async -> (input: Double?, output: Double?) {
        guard let connection else { return (nil, nil) }
        return await withCheckedContinuation { continuation in
            connection.statistics { report in
                var input: Double?
                var output: Double?
                for stat in report.statistics.values where stat.values["kind"] as? String == "audio" {
                    guard let level = (stat.values["audioLevel"] as? NSNumber)?.doubleValue else { continue }
                    if stat.type == "media-source" { input = level }
                    if stat.type == "inbound-rtp" { output = level }
                }
                continuation.resume(returning: (input, output))
            }
        }
    }

    func setMuted(_ muted: Bool) { microphone?.isEnabled = !muted }

    /// Sends silence in place of the room. The line stays a live one, which the voice service needs before
    /// it will speak, but nothing the microphone hears leaves the device.
    func sendSilence() { microphoneSource?.volume = 0 }

    func close() {
        channel?.close()
        connection?.close()
        channel = nil
        connection = nil
    }

    static func setAudio(active: Bool, session: AVAudioSessionBox) {
        let audio = RTCAudioSession.sharedInstance()
        if active { audio.audioSessionDidActivate(session.value) } else { audio.audioSessionDidDeactivate(session.value) }
        audio.isAudioEnabled = active
    }

    /// Goes through WebRTC's session, because it owns the audio during a call. Turning this off
    /// returns to AirPods if they're connected, otherwise the earpiece. Returns where audio went.
    static func setSpeaker(_ on: Bool) -> Bool {
        let audio = RTCAudioSession.sharedInstance()
        audio.lockForConfiguration()
        defer { audio.unlockForConfiguration() }
        try? audio.overrideOutputAudioPort(on ? .speaker : .none)
        return isOnSpeaker
    }

    /// Only the earpiece counts: headphones, Bluetooth and CarPlay keep the call.
    nonisolated static func shouldStartOnSpeaker(_ outputs: [AVAudioSession.Port]) -> Bool {
        !outputs.isEmpty && outputs.allSatisfy { $0 == .builtInReceiver }
    }

    /// A call starts from a tap on the screen, so the phone is in your hand, not at your ear.
    @discardableResult
    static func startOnSpeakerIfNeeded() -> Bool {
        if shouldStartOnSpeaker(AVAudioSession.sharedInstance().currentRoute.outputs.map(\.portType)) {
            return setSpeaker(true)
        }
        return isOnSpeaker
    }

    static var isOnSpeaker: Bool {
        AVAudioSession.sharedInstance().currentRoute.outputs.contains { $0.portType == .builtInSpeaker }
    }

    static func useCallKitAudio() {
        let audio = RTCAudioSession.sharedInstance()
        audio.useManualAudio = true
        audio.isAudioEnabled = false
        callKitAudio.withLock { $0 = true }
    }

    /// A call whose voice isn't WebRTC plays and records with AVAudioSession itself.
    static func releaseCallKitAudio() { callKitAudio.withLock { $0 = false } }

    private static let callKitAudio = Mutex(false)

    /// CallKit's audio, handed to WebRTC on the spot, but only while a GPT-Live call holds it.
    static func setAudioIfLive(active: Bool, session: AVAudioSessionBox) {
        guard callKitAudio.withLock({ $0 }) else { return }
        setAudio(active: active, session: session)
    }
}

extension VoiceLink: RTCPeerConnectionDelegate {
    func peerConnection(_ peer: RTCPeerConnection, didChange state: RTCSignalingState) {}
    func peerConnection(_ peer: RTCPeerConnection, didAdd stream: RTCMediaStream) {}
    func peerConnection(_ peer: RTCPeerConnection, didRemove stream: RTCMediaStream) {}
    func peerConnectionShouldNegotiate(_ peer: RTCPeerConnection) {}
    func peerConnection(_ peer: RTCPeerConnection, didGenerate candidate: RTCIceCandidate) {}
    func peerConnection(_ peer: RTCPeerConnection, didRemove candidates: [RTCIceCandidate]) {}
    func peerConnection(_ peer: RTCPeerConnection, didOpen dataChannel: RTCDataChannel) {}

    func peerConnection(_ peer: RTCPeerConnection, didChange state: RTCIceConnectionState) {
        if state == .failed || state == .closed { onLost?() }
    }

    func peerConnection(_ peer: RTCPeerConnection, didChange state: RTCIceGatheringState) {
        if state == .complete { finishGathering() }
    }
}

extension VoiceLink: RTCDataChannelDelegate {
    func dataChannelDidChangeState(_ channel: RTCDataChannel) {
        if channel.readyState == .open { onOpen?() }
    }

    func dataChannel(_ channel: RTCDataChannel, didReceiveMessageWith buffer: RTCDataBuffer) {
        onEvent?(buffer.data)
    }
}

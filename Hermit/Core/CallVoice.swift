import AVFoundation
import Foundation

/// The voice side of a call: something that talks with the caller and decides when a request needs the real
/// bot. GPT-Live does it all in one live model. The Mac and this device do it with speech-to-text, a small
/// model with one `delegate` tool, and a speech voice. Everything else about a call is shared, in CallSession.
@MainActor
protocol CallVoice: AnyObject {
    var onEvent: ((CallVoiceEvent) -> Void)? { get set }
    /// Starts the voice. Throws an error worded for the caller.
    func connect(_ setup: CallSetup) async throws
    /// Something for the voice to put into its own words: a cue to greet, progress, a result. `endsJob` is
    /// true for a job's last word.
    func say(_ text: String, endsJob: Bool)
    func setMuted(_ muted: Bool)
    /// Live loudness from 0 to 1 for the caller and the voice, or nil when unknown.
    func levels() async -> (input: Double?, output: Double?)
    /// Stops the voice mid-sentence and listens. GPT-Live hears interruptions itself, so it ignores this.
    func interrupt()
    /// True while a tap on the call bar would stop the voice.
    var canInterrupt: Bool { get }
    /// True while the voice is working out what to say.
    var isThinking: Bool { get }
    /// CallKit's audio is ready, or gone.
    func audio(active: Bool, session: AVAudioSessionBox)
    func setSpeaker(_ on: Bool) -> Bool
    func startOnSpeakerIfNeeded() -> Bool
    var isOnSpeaker: Bool { get }
    func close()
}

enum CallVoiceEvent {
    /// The call is live and the caller can talk.
    case opened
    case heard(String)
    case said(String)
    /// Work for the bot. A nil request means "what the caller just said".
    case delegate(id: String?, request: String?)
    case closed
    case lost(String)
}

/// What every voice is given to start with.
struct CallSetup {
    let api: HermesAPI
    let bot: Bot
    let service: CallService
    let briefing: String
    /// The phone's short version of the chat, for a Mac too old to build its own.
    let context: String?
    let session: String?
    let status: String?
}

/// Who carries a call. Stored as `voiceBilling`, the key the first two always used.
enum CallService: String, CaseIterable, Sendable {
    case api, subscription, mac, apple

    static var chosen: CallService? {
        UserDefaults.standard.string(forKey: "voiceBilling").flatMap(CallService.init(rawValue:))
    }

    /// GPT-Live, reached over WebRTC through the Mac.
    var isLive: Bool { self == .api || self == .subscription }

    @MainActor var title: String {
        switch self {
        case .api: "OpenAI API key"
        case .subscription: "Codex subscription"
        case .mac: "Hermes on your \(Host.name)"
        case .apple: "Apple on this \(Device.name)"
        }
    }

    @MainActor var detail: String {
        switch self {
        case .api: "OpenAI charges your key, about $0.05 a minute"
        case .subscription: "The ChatGPT sign-in Hermes has for Codex, within that plan's limits"
        case .mac: "Hermes's own voice and a model it's set up with. Either may be online."
        case .apple: "Apple's speech, voices and on-device model"
        }
    }
}

/// The model a call through the Mac talks with, chosen in Settings. Empty means the Mac's own pick.
enum MacCallModel {
    static let key = "voiceMacModel"
    static var chosen: String? { UserDefaults.standard.string(forKey: key).flatMap { $0.isEmpty ? nil : $0 } }
}

/// The speaker for a call that isn't on WebRTC. Plain AVAudioSession, which owns the audio there.
enum CallSpeaker {
    static func set(_ on: Bool) -> Bool {
        do {
            try AVAudioSession.sharedInstance().overrideOutputAudioPort(on ? .speaker : .none)
        } catch {
            VoiceLog.note("speaker: couldn't switch \(on ? "on" : "off"): \(error)")
        }
        VoiceLog.session("speaker \(on ? "on" : "off")")
        return isOn
    }

    static func startIfNeeded() -> Bool {
        if VoiceLink.shouldStartOnSpeaker(AVAudioSession.sharedInstance().currentRoute.outputs.map(\.portType)) {
            return set(true)
        }
        return isOn
    }

    static var isOn: Bool { VoiceLink.isOnSpeaker }
}

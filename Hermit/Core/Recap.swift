import AVFoundation
import Observation
import SwiftUI

/// "Where we left off": a few sentences on where a chat stands, offered when you come back to it after a
/// while. The Mac writes it once for each state of the chat, and it can be read aloud.
enum Recap {
    /// Hours a chat must go unopened on this device before it's offered. Zero is off, which is how it starts.
    static let afterKey = "recap.afterHours"
    static let voiceKey = "recap.voice"
    static let choices: [(Int, String)] = [(0, "Off"), (1, "1 hour"), (4, "4 hours"), (8, "8 hours"), (24, "1 day"), (72, "3 days")]

    enum Voice: String, CaseIterable, Sendable {
        /// Apple's voice on this device, which needs nothing from the Mac.
        case apple
        /// Whatever voice Hermes is set up with on the Mac, such as a local model.
        case mac
        /// OpenAI's, with the API key saved on the Mac for calls.
        case openai
        /// ChatGPT's own voice, through the ChatGPT sign-in Hermes has on the Mac. The same voice calls use.
        case chatgpt
    }

    static var afterHours: Int { UserDefaults.standard.integer(forKey: afterKey) }
    static var isOn: Bool { afterHours > 0 }
    static var voice: Voice { Voice(rawValue: UserDefaults.standard.string(forKey: voiceKey) ?? "") ?? .apple }

    static func seenKey(profile: String, session: String) -> String { "recap.seen.\(profile):\(session)" }

    /// A chat is due when it was last on screen here at least that long ago. One never opened on this
    /// device isn't due: the first visit only starts the clock.
    nonisolated static func isDue(seen: Date?, now: Date, afterHours: Int) -> Bool {
        guard afterHours > 0, let seen else { return false }
        return now.timeIntervalSince(seen) >= Double(afterHours) * 3600
    }

    /// "8 hours", "2 days": how long it has been, for the card's small print.
    nonisolated static func away(seen: Date, now: Date) -> String {
        let hours = Int(now.timeIntervalSince(seen) / 3600)
        if hours < 1 { return "a while" }
        if hours < 48 { return hours == 1 ? "1 hour" : "\(hours) hours" }
        return "\(hours / 24) days"
    }
}

struct ChatRecap: Decodable, Equatable, Sendable {
    let text: String?
    var at: Double?
}

/// The inbox's own summary, across the chats the owner picked. Written and kept on the Mac.
struct InboxOverview: Decodable, Equatable, Sendable {
    struct Choice: Decodable, Equatable, Hashable, Sendable {
        let profile: String
        let name: String
    }
    var on: Bool
    /// The bots it reads.
    var bots: [String]
    /// Whether it's told what's waiting on you.
    var waiting: Bool
    let text: String?
    let at: Double?
    let running: Bool
    let problem: String?
    /// Every bot it could read, for the settings.
    let choices: [Choice]

    /// What turning it on or off sends. On keeps the bots shown as chosen, so a list nobody saved isn't left for the
    /// computer to fill in.
    func switched(on: Bool) -> [String: any Sendable] { on ? ["on": true, "bots": bots] : ["on": false] }

    mutating func reads(_ profile: String, _ include: Bool) {
        bots.removeAll { $0 == profile }
        if include { bots.append(profile) }
    }
}

/// Which voices the Mac can speak with.
struct SpeechStatus: Decodable, Equatable, Sendable {
    struct Voice: Decodable, Equatable, Sendable {
        let available: Bool
        var name: String?
    }
    let mac: Voice
    let openai: Voice
}

/// Reads a summary aloud: with the Mac's voice or OpenAI's when chosen and reachable, and with this
/// device's own voice otherwise, so Play always plays something.
@MainActor
@Observable
final class RecapPlayer: NSObject {
    enum State: Equatable { case idle, loading, playing }
    private(set) var state = State.idle
    /// Set when the chosen voice couldn't be used and this device's spoke instead.
    private(set) var note: String?

    @ObservationIgnored private let synthesizer = AVSpeechSynthesizer()
    @ObservationIgnored private var player: AVAudioPlayer?
    @ObservationIgnored private var live: LiveReader?
    /// Bumped on every play and stop, so a sound that arrives after Stop isn't played.
    @ObservationIgnored private var turn = 0

    override init() {
        super.init()
        synthesizer.delegate = self
    }

    func toggle(_ text: String, voice: Recap.Voice, api: HermesAPI?) {
        if state == .idle { play(text, voice: voice, api: api) } else { stop() }
    }

    func play(_ text: String, voice: Recap.Voice, api: HermesAPI?) {
        stop()
        turn += 1
        let mine = turn
        note = nil
        guard voice != .apple, let api else { return speakHere(text) }
        state = .loading
        if voice == .chatgpt {
            let reader = LiveReader()
            live = reader
            Task {
                let spoke = await reader.read(text, api: api) { [weak self] in
                    if self?.turn == mine { self?.state = .playing }
                }
                guard mine == turn else { return }
                live = nil
                if spoke {
                    finished()
                } else {
                    note = (reader.problem ?? "ChatGPT's voice didn't answer.") + " This device read it."
                    speakHere(text)
                }
            }
            return
        }
        Task {
            let sound = try? await api.speech(text, voice: voice.rawValue)
            guard mine == turn else { return }
            if let sound, let made = try? AVAudioPlayer(data: sound) {
                made.delegate = self
                player = made
                prepareAudio()
                if made.play() {
                    state = .playing
                    return
                }
            }
            note = voice == .mac ? "Your \(Host.name)'s voice didn't answer, so this device read it." : "OpenAI's voice didn't answer, so this device read it."
            speakHere(text)
        }
    }

    func stop() {
        turn += 1
        live?.stop()
        live = nil
        player?.stop()
        player = nil
        if synthesizer.isSpeaking { synthesizer.stopSpeaking(at: .immediate) }
        if state != .idle { finished() }
    }

    private func speakHere(_ text: String) {
        prepareAudio()
        state = .playing
        synthesizer.speak(AVSpeechUtterance(string: text))
    }

    /// Speech should play with the ring switch off, and quieten music rather than stop it.
    private func prepareAudio() {
        let audio = AVAudioSession.sharedInstance()
        try? audio.setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
        try? audio.setActive(true)
    }

    fileprivate func finished() {
        state = .idle
        player = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
}

extension RecapPlayer: AVSpeechSynthesizerDelegate, AVAudioPlayerDelegate {
    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor in self.finished() }
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in self.finished() }
    }
}

/// Reads a text aloud in ChatGPT's voice. There's no plain "text in, sound out" service behind a ChatGPT
/// sign-in, only the live voice that calls use. So this opens a short call with the microphone muted, asks
/// the voice to read the text as written, and hangs up when it stops talking.
@MainActor
final class LiveReader {
    private var link: VoiceLink?
    private var opened = false
    private var lastHeard: Date?
    private var stopped = false
    /// Why it didn't read, in words for the card. Each step that can fail says which one it was.
    private(set) var problem: String?

    static let instructions = """
    You are reading a short note aloud to its owner. When you are given the note, read it out exactly as it \
    is written, word for word, in a warm and natural voice. Add nothing before or after it, don't comment on \
    it, don't ask anything, and then stay silent.
    """

    /// True once the text has been spoken. False if the voice never started, so something else can read it.
    func read(_ text: String, api: HermesAPI, started: @escaping @MainActor () -> Void) async -> Bool {
        // The live voice only works over a two-way audio session, which iOS won't open without the microphone.
        guard await AVAudioApplication.requestRecordPermission(), !stopped else {
            problem = "ChatGPT's voice needs the microphone allowed for Hermit in Settings, though it stays muted."
            return false
        }
        let link = VoiceLink()
        self.link = link
        link.onOpen = { [weak self] in Task { @MainActor in self?.opened = true } }
        link.onLost = { [weak self] in Task { @MainActor in self?.stopped = true } }
        link.onEvent = { [weak self] data in
            guard let event = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let type = event["type"] as? String else { return }
            Task { @MainActor in
                if type == "output_transcript.added" { self?.lastHeard = .now }
            }
        }
        do {
            let audio = AVAudioSession.sharedInstance()
            try audio.setCategory(.playAndRecord, mode: .voiceChat, options: [.defaultToSpeaker, .allowBluetoothHFP])
            try audio.setActive(true)
            // The app switches WebRTC's sound on and off itself, as it does for a call.
            VoiceLink.useCallKitAudio()
            VoiceLink.setAudio(active: true, session: AVAudioSessionBox(value: audio))
            let offer = try await link.makeOffer()
            link.sendSilence()
            let answer = try await api.startVoice(offer: offer, billing: "subscription",
                                                  voice: VoiceCatalog.defaultVoice(for: "subscription"),
                                                  instructions: Self.instructions, context: nil, reader: true)
            try await link.accept(answer: answer)
            // Switched on again now there's a line to carry it. Before the line exists, WebRTC may not
            // have started its audio at all.
            VoiceLink.setAudio(active: true, session: AVAudioSessionBox(value: audio))
        } catch {
            NSLog("Hermit reader: couldn't start (\(type(of: error)))")
            problem = "ChatGPT's voice couldn't start: \(AppStore.friendly(error))"
            close()
            return false
        }
        // Wait for the line to open, hand over the text, then listen for the voice to start and to stop.
        // To the speaker, as any other voice reading aloud, unless headphones are in. A call's audio goes to
        // the earpiece by itself, and WebRTC can put it back there while it connects, so it's said twice.
        _ = VoiceLink.startOnSpeakerIfNeeded()
        guard await wait(seconds: 15, until: { self.opened }) else {
            NSLog("Hermit reader: the line never opened")
            problem = "ChatGPT's voice couldn't connect."
            close()
            return false
        }
        _ = VoiceLink.startOnSpeakerIfNeeded()
        link.send(["type": "session.context.append", "channel": "speakable",
                   "content": [["type": "input_text", "text": "Read this note aloud exactly as written:\n\n\(text)"]]])
        // It answers within a couple of seconds when it's going to. A device with no microphone, such as the
        // simulator on a Mac without one, sends it no sound at all, and then it never speaks.
        guard await wait(seconds: 15, until: { self.lastHeard != nil }) else {
            NSLog("Hermit reader: connected, but the voice never spoke")
            problem = "ChatGPT's voice connected but never spoke."
            close()
            return false
        }
        started()
        // Its words arrive a little ahead of its voice, so the pause after the last ones is a generous one.
        _ = await wait(seconds: 120, until: { Date.now.timeIntervalSince(self.lastHeard ?? .now) > 3.5 })
        let finished = !stopped
        close()
        return finished
    }

    func stop() {
        stopped = true
        close()
    }

    private func wait(seconds: Double, until done: @MainActor () -> Bool) async -> Bool {
        let deadline = Date.now.addingTimeInterval(seconds)
        while Date.now < deadline {
            if stopped { return false }
            if done() { return true }
            try? await Task.sleep(for: .milliseconds(150))
        }
        return false
    }

    private func close() {
        guard let link else { return }
        self.link = nil
        link.send(["type": "session.close"])
        link.close()
        let audio = AVAudioSession.sharedInstance()
        VoiceLink.setAudio(active: false, session: AVAudioSessionBox(value: audio))
        try? audio.setActive(false, options: .notifyOthersOnDeactivation)
    }
}

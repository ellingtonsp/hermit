import AVFoundation
import Foundation

/// GPT-Live over WebRTC, in client delegation mode: the live model talks with the caller, decides by itself
/// when work needs the bot, and paraphrases whatever it's handed. See docs/VOICE.md.
@MainActor
final class LiveVoice: CallVoice {
    var onEvent: ((CallVoiceEvent) -> Void)?
    private var link: VoiceLink?
    private var billing = VoiceCatalog.defaultBilling
    private var delegationID: String?

    var canInterrupt: Bool { false }
    var isThinking: Bool { false }

    /// WebRTC must leave the audio to CallKit, which hands it over in didActivate.
    static func prepareForCallKit() { VoiceLink.useCallKitAudio() }

    func connect(_ setup: CallSetup) async throws {
        billing = setup.service.rawValue
        seenTypes = []
        VoiceLog.note("live \(billing): briefing \(setup.briefing.count) chars, chat shared: \(setup.context == nil ? "no" : "yes")")
        let link = VoiceLink()
        self.link = link
        link.onEvent = { [weak self] data in Task { @MainActor in self?.handle(data) } }
        link.onOpen = { [weak self] in Task { @MainActor in self?.onEvent?(.opened) } }
        link.onLost = { [weak self] in Task { @MainActor in self?.onEvent?(.lost("The call dropped")) } }
        let offer = try await link.makeOffer()
        let answer = try await setup.api.startVoice(offer: offer, billing: billing,
                                                    voice: VoiceCatalog.voice(for: setup.bot, billing: billing),
                                                    instructions: setup.briefing, context: setup.context,
                                                    session: setup.session, status: setup.status)
        try await link.accept(answer: answer)
    }

    /// Event types already logged on this call, so the log names each once.
    private var seenTypes: Set<String> = []

    /// What the service says it's running with, measured and never quoted: GPT-Live answered "I'm ChatGPT"
    /// with the bot's name, character, memory and chat in the instructions the bridge sent.
    private func logSession(_ type: String, _ event: [String: Any]) {
        // Session and context events are logged every time, since they can say what the voice was given.
        let telling = type.hasPrefix("session.") && !type.hasPrefix("session.usage")
        guard seenTypes.insert(type).inserted || telling else { return }
        var texts: [(path: String, text: String)] = []
        Self.collectTexts(event, path: "", into: &texts)
        let long = texts.filter { $0.text.count >= 80 }.map { "\($0.path) \($0.text.count) chars [\(Self.markers($0.text))]" }
        VoiceLog.note("live \(billing): event \(type), keys \(event.keys.sorted().joined(separator: ","))"
                      + (long.isEmpty ? "" : "; " + long.joined(separator: "; ")))
    }

    /// Which parts of the bridge's instructions a text holds: name, soul, caller, memory, chat, closing.
    /// Also whether it names ChatGPT, which would be the service's own persona.
    nonisolated static func markers(_ text: String) -> String {
        let parts = ["Your name is", "Who you are.", "What you know about the caller", "What you remember about your work",
                     "Recent messages, oldest first", "Remember: you are"]
        return parts.map { text.contains($0) ? "y" : "n" }.joined() + (text.contains("ChatGPT") ? " mentions ChatGPT" : "")
    }

    nonisolated static func collectTexts(_ value: Any, path: String, into texts: inout [(path: String, text: String)]) {
        switch value {
        case let text as String: texts.append((path, text))
        case let object as [String: Any]:
            for (key, inner) in object { collectTexts(inner, path: path.isEmpty ? key : "\(path).\(key)", into: &texts) }
        case let list as [Any]:
            for (index, inner) in list.enumerated() { collectTexts(inner, path: "\(path)[\(index)]", into: &texts) }
        default: break
        }
    }

    func handle(_ data: Data) {
        guard let event = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let type = event["type"] as? String else { return }
        logSession(type, event)
        let item = event["item"] as? [String: Any]
        switch type {
        // The two services name the same things differently: an API key's events start with "session.".
        case "input_transcript.added", "session.input_transcript.delta":
            onEvent?(.heard(Self.spoken(item, event)))
        case "output_transcript.added", "session.output_transcript.delta":
            onEvent?(.said(Self.spoken(item, event)))
        case "delegation.created":
            delegationID = item?["id"] as? String
            let given = (item?["content"] as? [[String: Any]] ?? []).compactMap { $0["text"] as? String }.joined(separator: " ")
            onEvent?(.delegate(id: delegationID, request: given.isEmpty ? nil : given))
        case "session.delegation.created":
            delegationID = (event["delegation"] as? [String: Any])?["id"] as? String
            // It carries no wording, so the request is what was just heard, whose last words can come after it.
            Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(400))
                guard let self, self.link != nil else { return }
                self.onEvent?(.delegate(id: self.delegationID, request: nil))
            }
        case "session.closed":
            onEvent?(.closed)
        default:
            break
        }
    }

    nonisolated static func spoken(_ item: [String: Any]?, _ event: [String: Any]) -> String {
        (item?["text"] as? String) ?? (item?["transcript"] as? String) ?? (event["delta"] as? String) ?? (event["text"] as? String) ?? ""
    }

    /// Sends text for the voice model to say in its own words. The two services differ.
    func say(_ text: String, endsJob: Bool) {
        link?.send(Self.speakable(text, billing: billing, delegation: delegationID))
        if endsJob { delegationID = nil }
    }

    /// An API key's service wants `delegation_id` every time, null outside a job. Left out or empty, it's refused
    /// and nothing is said.
    nonisolated static func speakable(_ text: String, billing: String, delegation: String?) -> [String: Any] {
        if billing == "api" {
            return ["type": "session.commentary.append", "content": text, "delegation_id": delegation ?? NSNull(),
                    "event_id": UUID().uuidString]
        }
        let content: [[String: Any]] = [["type": "input_text", "text": text]]
        guard let delegation else { return ["type": "session.context.append", "channel": "speakable", "content": content] }
        return ["type": "delegation.context.append", "channel": "speakable", "delegation_item_id": delegation, "content": content]
    }

    func setMuted(_ muted: Bool) { link?.setMuted(muted) }

    func levels() async -> (input: Double?, output: Double?) {
        guard let link else { return (nil, nil) }
        return await link.levels()
    }

    func interrupt() {}

    /// WebRTC was already handed the audio in CallKit's own callback. This only picks the route.
    func audio(active: Bool, session: AVAudioSessionBox) {
        if active { VoiceLink.startOnSpeakerIfNeeded() }
    }

    func setSpeaker(_ on: Bool) -> Bool { VoiceLink.setSpeaker(on) }
    func startOnSpeakerIfNeeded() -> Bool { VoiceLink.startOnSpeakerIfNeeded() }
    var isOnSpeaker: Bool { VoiceLink.isOnSpeaker }

    func close() {
        link?.send(["type": "session.close"])
        let closing = link
        link = nil
        Task {
            try? await Task.sleep(for: .milliseconds(400))
            closing?.close()
        }
    }
}

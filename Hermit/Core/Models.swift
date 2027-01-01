import Foundation
import UIKit

/// A chat identity in the app: a Hermes profile plus a look and one API session.
struct Bot: Codable, Identifiable, Hashable, Sendable {
    var id = UUID()
    var profile: String
    var name: String
    var shape: AvatarShape
    var color: BotColor
    var sessionId: String?
    /// Nil for a profile's main bot, which lives in the shared Bot Chat. True for a separate chat.
    var sideChat: Bool?
    /// False once unpinned, so a pin set in Hermes doesn't return on the next sync.
    var pinned: Bool?
    /// Hermes' own hide flag for a main bot, kept in sync both ways. Local for a side chat.
    var hidden: Bool?
    /// True once customized in the app, so Hermes's name and face stop replacing it.
    var customLook: Bool?
    /// Per-service voice overrides, because the two services have different voices.
    var voices: [String: String]?

    /// True when a main bot was moved off its Bot Chat from the chat's session pills, so looking up the
    /// Bot Chat leaves `sessionId` alone. Nil follows the Bot Chat.
    var pickedSession: Bool?

    var usesBotChat: Bool { sideChat != true }
    /// A main bot that's on its Bot Chat, rather than another session picked from its pills.
    var followsBotChat: Bool { usesBotChat && pickedSession != true }

    /// Whether Hermes could have a profile by this name. A copy of a profile's folder, named something like
    /// "sales.bak-2026-01-01", can't be one, though an older Mac offered it as a bot.
    static func isProfileName(_ name: String) -> Bool {
        name.wholeMatch(of: /[a-z0-9][a-z0-9_-]{0,63}/) != nil
    }

    static func displayName(for profile: String) -> String {
        if profile == "default" { return "Hermes" }
        let small: Set<String> = ["of", "and", "the"]
        return profile.split(separator: "-").enumerated().map { index, word in
            let text = String(word)
            return index > 0 && small.contains(text) ? text : text.prefix(1).uppercased() + text.dropFirst()
        }.joined(separator: " ")
    }
}

/// Any JSON value, kept as it came, for a calling button's arguments.
indirect enum CardValue: Codable, Equatable, Hashable, Sendable {
    case string(String), number(Double), bool(Bool), list([CardValue]), object([String: CardValue]), null

    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .null }
        else if let v = try? c.decode(Bool.self) { self = .bool(v) }
        else if let v = try? c.decode(Double.self) { self = .number(v) }
        else if let v = try? c.decode(String.self) { self = .string(v) }
        else if let v = try? c.decode([CardValue].self) { self = .list(v) }
        else { self = .object((try? c.decode([String: CardValue].self)) ?? [:]) }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .string(let v): try c.encode(v)
        case .number(let v): try c.encode(v)
        case .bool(let v): try c.encode(v)
        case .list(let v): try c.encode(v)
        case .object(let v): try c.encode(v)
        case .null: try c.encodeNil()
        }
    }

    /// Short and readable, for showing what a button will send.
    var summary: String {
        switch self {
        case .string(let v): v
        case .number(let v): String(format: "%g", v)
        case .bool(let v): v ? "yes" : "no"
        case .list(let v): v.map(\.summary).joined(separator: ", ")
        case .object(let v): v.keys.sorted().map { "\($0): \(v[$0]!.summary)" }.joined(separator: ", ")
        case .null: "none"
        }
    }
}

/// One native building block of a card: text, fields, chips, metrics, progress, list, table, sparkline, image or
/// divider. Read leniently, so a block this app doesn't know, or a field of the wrong kind, never loses the card.
struct CardBlock: Codable, Equatable, Hashable, Sendable {
    struct Item: Codable, Equatable, Hashable, Sendable {
        var label, value, text, tint, delta, trend, title, detail, trailing, symbol: String?
        /// A bot's profile name: its face leads the list item, in place of the symbol.
        var bot: String?
        var done: Bool?
        /// For bars, a donut and rings: how much, as a plain number.
        var amount: Double?
        /// The step of a timeline that's under way.
        var now: Bool?

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            func string(_ key: CodingKeys) -> String? {
                (try? c.decode(String.self, forKey: key)) ?? (try? c.decode(Double.self, forKey: key)).map { String(format: "%g", $0) }
            }
            label = string(.label); value = string(.value); text = string(.text); tint = string(.tint)
            delta = string(.delta); trend = string(.trend); title = string(.title); detail = string(.detail)
            trailing = string(.trailing); symbol = string(.symbol); bot = string(.bot)
            done = try? c.decode(Bool.self, forKey: .done)
            amount = try? c.decode(Double.self, forKey: .amount); now = try? c.decode(Bool.self, forKey: .now)
        }
    }

    var type: String
    var text, style, label, detail, tint, url, alt: String?
    /// For an image block without a url: the bot whose face it shows.
    var bot: String?
    /// For an input block: its id, kind (text, toggle, choice, date or number), hint and choices.
    var id, kind, placeholder: String?
    var options: [String]?
    var value: Double?
    /// An input's starting value when it isn't a number.
    var valueText: String?
    var valueBool: Bool?
    var items: [Item]?
    var columns: [String]?
    var rows: [[String]]?
    var values: [Double]?
    /// How to draw it: a chart, a donut and so on. `type` is the plain block nearest to it, which is what an app
    /// that doesn't know the look shows. See `CardDrawingView`.
    var look: String?
    var symbol, unit: String?
    var target: Double?
    var labels: [String]?
    var series: [Series]?

    struct Series: Codable, Equatable, Hashable, Sendable {
        var name, tint: String?
        var values: [Double]
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        type = (try? c.decode(String.self, forKey: .type)) ?? "unknown"
        text = try? c.decode(String.self, forKey: .text)
        style = try? c.decode(String.self, forKey: .style)
        label = try? c.decode(String.self, forKey: .label)
        detail = try? c.decode(String.self, forKey: .detail)
        tint = try? c.decode(String.self, forKey: .tint)
        url = try? c.decode(String.self, forKey: .url)
        alt = try? c.decode(String.self, forKey: .alt)
        bot = try? c.decode(String.self, forKey: .bot)
        value = try? c.decode(Double.self, forKey: .value)
        valueBool = try? c.decode(Bool.self, forKey: .value)
        valueText = try? c.decode(String.self, forKey: .value)
        id = try? c.decode(String.self, forKey: .id)
        kind = try? c.decode(String.self, forKey: .kind)
        placeholder = try? c.decode(String.self, forKey: .placeholder)
        options = try? c.decode([String].self, forKey: .options)
        items = try? c.decode([Item].self, forKey: .items)
        columns = try? c.decode([String].self, forKey: .columns)
        rows = try? c.decode([[String]].self, forKey: .rows)
        values = try? c.decode([Double].self, forKey: .values)
        look = try? c.decode(String.self, forKey: .look)
        symbol = try? c.decode(String.self, forKey: .symbol)
        unit = try? c.decode(String.self, forKey: .unit)
        target = try? c.decode(Double.self, forKey: .target)
        labels = try? c.decode([String].self, forKey: .labels)
        series = try? c.decode([Series].self, forKey: .series)
    }
}

/// A structured card from the `hermes_card` plugin tool, stored in the transcript as its result.
struct RichCard: Codable, Equatable, Sendable {
    struct Field: Codable, Equatable, Hashable, Sendable {
        let label: String
        let value: String
    }

    /// `message` is sent to the agent as the next turn. `url` opens directly. `call` runs one of the bot's
    /// connector tools on the Mac, with `with` as its arguments, always after the user confirms, whatever the card says.
    struct Action: Codable, Equatable, Hashable, Sendable {
        let label: String
        var style: String?
        var message: String?
        var url: String?
        /// Text for the clipboard, exactly as the bot wrote it. It stays on the device and never answers the card.
        var copy: String?
        var call: String?
        var with: [String: CardValue]?
        var done: String?
        var show: Bool?
        /// Runs on its own on the Mac when tapped, apart from the chat. See `SoloJob`.
        var solo: Bool?
        /// With solo: who or what it's about, so taps about the same thing take turns there.
        var about: String?
        /// What the user entered on the card, set on the way out when the button is tapped.
        var inputs: [String: CardValue]?
    }

    var app: String?
    var title: String?
    var subtitle: String?
    var fields: [Field]?
    var body: String?
    var status: String?
    var url: String?
    var actions: [Action]?
    var mail: Mail?
    var event: Event?
    var reminders: [Reminder]?
    var message: Message?
    var thread: Thread?
    /// Something for the owner to type into a page in the bot browser. See `BrowserEntryCardBody`.
    var browser: BrowserEntry?
    /// Native building blocks under the title. See `CardBlock`.
    var blocks: [CardBlock]?
    /// Set by a bot that will update this card later: a newer card with the same id replaces it in place.
    var id: String?
    struct Decision: Codable, Equatable, Sendable {
        let token: String
        let revision: Int
        let state: String
    }
    var decision: Decision?
    var decisionAnswer: String? {
        switch decision?.state {
        case "answered": "Answered"
        case "dismissed": "Not needed"
        case "superseded": "Replaced"
        case "expired": "Expired"
        case "working": "Working"
        case "uncertain": "Check result"
        default: nil
        }
    }
    /// Set by a bot on a card that tells rather than asks. Its buttons are offers, so it never waits on you.
    var info: Bool?
    /// The card's own look, when the bot gave it one. See `CardLook`.
    var icon: Icon?
    var tint: String?
    var cover: Cover?

    struct Icon: Codable, Equatable, Sendable {
        var symbol, emoji, bot, site, tint: String?
    }

    /// Across the top: a drawn pattern, or a picture from the web.
    struct Cover: Codable, Equatable, Sendable {
        var style, url, alt, symbol, emoji, tint: String?
    }

    /// Part of a conversation a bot read from Messages.
    struct Thread: Codable, Equatable, Sendable {
        struct Line: Codable, Equatable, Hashable, Sendable {
            var fromMe: Bool
            var text: String
            var time: String?

            enum CodingKeys: String, CodingKey {
                case text, time
                case fromMe = "from_me"
            }
        }

        var with: String
        /// Where a reply goes: a phone number, email, or several for a group.
        var handles: [String]?
        var messages: [Line]
    }

    /// What a bot asks the owner to type into the bot browser: a password, a code. It goes from the card straight
    /// into a tab on `site`, through the bridge, and never into the chat.
    struct BrowserEntry: Codable, Equatable, Sendable {
        var site: String
        var label: String?
        var secret: Bool?
        var enter: Bool?
        var field: String?
        /// Not something to type: the owner does a step on the page themselves, such as a captcha.
        var takeover: Bool?
        /// The bot browser's tab the card came from, when Hermit read the page itself.
        var tab: String?
    }

    /// A text message the user sends from Apple's compose sheet.
    struct Message: Codable, Equatable, Sendable {
        var to: [String]
        var body: String
    }
    /// A Reminders list the bot suggests, by name.
    var reminderList: String?
    /// What the card is about, in a few words the bots reuse, such as "Tokyo trip". Cards, decisions and Tidings
    /// with the same subject are gathered on one page.
    var subject: String?

    enum CodingKeys: String, CodingKey {
        case app, title, subtitle, fields, body, status, url, actions, mail, event, reminders, message, thread, blocks, id, browser, subject, info
        case icon, tint, cover
        case reminderList = "reminder_list"
    }

    /// A calendar event the app can add. Times are ISO 8601, or a plain date for all-day events.
    struct Event: Codable, Equatable, Sendable {
        var title: String
        var start: String
        var end: String?
        var allDay: Bool?
        var location: String?
        var notes: String?
        /// A calendar the bot suggests, by name. Used only if you have one by that name.
        var calendar: String?
        /// People to invite: an email address each, or just a name when the bot didn't know the address.
        var guests: [String]?
        /// Whether the invitation should carry a Google Meet link.
        var meet: Bool?

        enum CodingKeys: String, CodingKey {
            case title, start, end, location, notes, calendar, guests, meet
            case allDay = "all_day"
        }
    }

    struct Reminder: Codable, Equatable, Hashable, Sendable {
        var title: String
        var due: String?
        var notes: String?
    }

    /// Hidden details of a mail draft.
    struct Mail: Codable, Equatable, Sendable {
        var from: String?
        var replyToMessageId: String?

        enum CodingKeys: String, CodingKey {
            case from
            case replyToMessageId = "reply_to_message_id"
        }
    }

    var buttons: [Action] { (actions ?? []).filter { $0.style != "option" } }

    /// Still there once the card is answered, since you often answer first and paste after.
    var copyButtons: [Action] { buttons.filter { $0.copy != nil } }

    /// What the card can be answered with away from the card itself, in the tray and the lists. A button that runs a
    /// connector isn't one: it shows what it will do and asks, which the card does.
    var answers: [Action] { (actions ?? []).filter { $0.message != nil && $0.call == nil } }

    var primaryAction: Action? { buttons.last { $0.style == "primary" } ?? buttons.last }

    /// A Mail card that only informs, such as what a bot did in your inbox, is no draft: nothing on it is
    /// edited or sent.
    var isMailDraft: Bool {
        info != true && primaryAction?.message != nil && ["mail", "email", "gmail"].contains((app ?? "").lowercased())
    }

    /// True only for a plain Send. Labels like "Don't send" or "Send later" must reach the agent instead.
    func sendsMail(_ action: Action) -> Bool {
        let labels = ["send", "send it", "send now", "send email", "send mail", "send reply"]
        return isMailDraft && action == primaryAction && labels.contains(action.label.lowercased())
    }

    private struct Envelope: Decodable { let card: RichCard }

    static func parse(toolResult text: String) -> RichCard? {
        try? JSONDecoder().decode(Envelope.self, from: Data(text.utf8)).card
    }
}

/// A bot's name and face from the Mac bridge.
struct BotInfo: Decodable, Sendable {
    let profile: String
    let title: String?
    let pinned: Bool?
    let hidden: Bool?
    let avatar: Int?
    var voiceCalls: Bool? = nil
    var voiceContext: Bool? = nil
    var nextMessage: Bool? = nil
}

struct BotInfoList: Decodable, Sendable { let bots: [BotInfo] }

/// Everything the app shows about a bot. Read-only except name, description and face.
struct BotDetails: Decodable, Sendable {
    struct Stats: Decodable, Sendable {
        let sessions: Int
        let messages: Int
        let tokens: Int
        let cost: Double
        let sources: [String: Int]
    }
    let title: String?
    let description: String?
    let model: String?
    let provider: String?
    let standalone: Bool
    let platforms: [String]
    let toolsets: [String]
    let skills: Int
    let personality: String?
    let stats: Stats
}

struct FaceOption: Decodable, Identifiable, Sendable {
    let kind: String
    let png: String
    var id: String { kind }
}

struct FaceSet: Decodable, Sendable {
    let seed: String
    let faces: [FaceOption]
}

/// What a watched Bot Chat turn is waiting on, from the Mac bridge.
struct ChatControls: Decodable, Sendable {
    struct Context: Decodable, Sendable {
        let percent: Int?
    }
    let running: Bool
    let generation: Int?
    let pending: [PendingControl]
    let context: Context?
    let model: String?
    /// The line the bot pinned under the header, and its mini apps. Absent from an older Mac setup.
    var status: PinnedStatus? = nil
    var apps: [MiniApp]? = nil
    /// The Mac passes on which jobs an approval keeps. Absent from an older one, which drops them.
    var choosesJobs: Bool? = nil
}

/// One line a bot keeps under its chat's header. Tapping it can open a link or one of its mini apps.
struct PinnedStatus: Decodable, Equatable, Sendable {
    let text: String
    var url: String? = nil
    var app: String? = nil
}

/// How one bot's status bar is set up: the owner's switches, every value with where it came from, and the feed.
struct BarSettings: Decodable, Equatable, Sendable {
    struct Value: Decodable, Identifiable, Equatable, Sendable {
        let key: String
        let text: String
        /// "bot", "feed" or "app".
        let source: String
        var hidden: Bool
        var id: String { key }
    }

    struct Sources: Decodable, Equatable, Sendable {
        var bot: Bool
        var feed: Bool
        var app: Bool
    }

    /// An address the Mac reads on a schedule to fill values without a turn from the bot.
    struct Feed: Decodable, Equatable, Sendable {
        let host: String
        var every: Int
        var at: Double? = nil
        var problem: String? = nil
    }

    var show: Bool
    var sources: Sources
    var values: [Value]
    var feed: Feed? = nil
    /// The line as it shows now, if anything does.
    var text: String? = nil
}

/// A mini app's own server, as the owner sees it before deciding: what runs and which secrets it's given.
struct MiniAppServer: Decodable, Equatable, Sendable {
    struct Secret: Decodable, Identifiable, Equatable, Sendable {
        let name: String
        /// Whether Hermes on the Mac already has a value for it. The value itself never leaves the Mac.
        let have: Bool
        /// False for a name a mini app can't be given, such as one of Hermes's own keys.
        let allowed: Bool
        var id: String { name }
    }

    let state: String
    var problem: String? = nil
    var command: String? = nil
    var secrets: [Secret]? = nil
    var log: String? = nil
    /// Stands for the command and secrets shown. Sent back with the OK, so the OK is only for what was on screen.
    var mark: String? = nil
    /// Whether macOS fences it in, so it can't read your home folder. Nil from a bridge that doesn't say.
    var sandboxed: Bool? = nil

    var needsOK: Bool { state == "needs_ok" }
    var isRunning: Bool { state == "running" }
}

/// A small web page a bot keeps in its own folder, opened from a button in its chat.
struct MiniApp: Decodable, Identifiable, Equatable, Sendable {
    let name: String
    let title: String
    var icon: String? = nil
    /// Set when the app has a server of its own. "needs_ok", "running", "stopped" or "problem".
    var server: ServerState? = nil
    var id: String { name }

    struct ServerState: Decodable, Equatable, Sendable {
        let state: String
        var problem: String? = nil
    }

    /// The bot's choice if it names a real symbol, else a neutral one.
    var symbol: String {
        if let icon, UIImage(systemName: icon) != nil { return icon }
        return "square.grid.2x2"
    }
}

struct MiniAppTicket: Decodable, Sendable {
    let path: String
    let title: String
}

struct ModelProvider: Decodable, Identifiable, Sendable {
    let slug: String
    let name: String
    let authenticated: Bool?
    let models: [String]?
    var id: String { slug }
}

struct ConfiguredModel: Decodable, Hashable, Sendable {
    let provider: String
    let model: String
}

struct ConfiguredModels: Decodable, Sendable { let models: [ConfiguredModel] }

struct ModelOptions: Decodable, Sendable {
    let providers: [ModelProvider]
    let model: String?
    let provider: String?
}

/// `confirm` means Hermes wrote nothing and wants the person to agree first.
struct ModelChange: Decodable, Sendable {
    let confirm: String?
    let failed: [String]?
}

/// Voices for each call service, which aren't interchangeable.
enum VoiceCatalog {
    static let subscription = ["arbor", "breeze", "cove", "ember", "glimmer", "juniper", "maple", "sol", "spruce", "vale"]
    static let api = ["marin", "cedar", "quartz", "ripple", "vesper", "willow", "stone", "gleam", "meridian",
                      "bossa", "tempo", "beacon", "delta", "cinder"]

    /// An OpenAI API key is what most people will have. A Codex subscription is offered once it's signed in on Hermes.
    static let defaultBilling = "api"

    /// A key wins when there is one, and a signed-in subscription is used when it's the only thing set up.
    static func firstChoice(apiKey: Bool, subscription: Bool) -> String {
        !apiKey && subscription ? "subscription" : defaultBilling
    }

    /// Stays listed while it's selected, so someone whose sign-in lapsed can see why calls stopped.
    static func offersSubscription(available: Bool?, selected: String) -> Bool {
        available == true || selected == "subscription"
    }

    static func voices(for billing: String) -> [String] {
        switch billing {
        case "api": api
        case "subscription": subscription
        default: []
        }
    }

    static func fallback(for billing: String) -> String { billing == "api" ? "marin" : "cove" }

    /// GPT-Live's voices are picked here. A call on the Mac speaks with Hermes's own voice, set up on the Mac,
    /// and one on this device with Apple's best installed voice.
    static func picksVoices(_ billing: String) -> Bool { billing == "api" || billing == "subscription" }

    static func fixedVoice(for billing: String) -> String {
        billing == "mac" ? "Hermes's own" : "Apple's"
    }

    static func defaultVoice(for billing: String) -> String {
        let saved = UserDefaults.standard.string(forKey: "defaultVoice.\(billing)")
        return saved.flatMap { voices(for: billing).contains($0) ? $0 : nil } ?? fallback(for: billing)
    }

    /// A bot's own choice wins, then the default.
    static func voice(for bot: Bot, billing: String) -> String {
        bot.voices?[billing].flatMap { voices(for: billing).contains($0) ? $0 : nil } ?? defaultVoice(for: billing)
    }
}

struct VoiceStatus: Decodable, Sendable {
    struct Option: Decodable, Sendable {
        let available: Bool
        let reason: String?
    }
    let subscription: Option
    let api: Option
    /// Calls heard and spoken on the Mac. Missing from a bridge older than 0.34.
    var mac: MacCalls?

    struct MacCalls: Decodable, Sendable {
        struct Model: Decodable, Sendable, Identifiable, Equatable {
            let id: String
            let name: String
            let provider: String
            let local: Bool
            /// Hermes's own default model, the one a bot runs on unless it's set to another.
            var `default`: Bool?
        }
        /// What Hermes is set to hear or speak with. A bridge before 0.34.1 doesn't say.
        struct Speech: Decodable, Sendable {
            let provider: String?
            let model: String?
            let voice: String?

            /// "local-kokoro · af_heart", from whichever of these Hermes has.
            var summary: String? {
                let parts = [provider, voice ?? model].compactMap { $0 }.filter { !$0.isEmpty }
                return parts.isEmpty ? nil : parts.joined(separator: " · ")
            }
        }
        let available: Bool
        let reason: String?
        let models: [Model]
        /// The Mac's own pick when none is chosen here.
        let model: String?
        var hears: Speech?
        var speaks: Speech?
    }
}

/// Dictation written out on the Mac. A bridge before 0.34.2 has no such route and answers 404.
struct DictationStatus: Decodable, Sendable, Equatable {
    let available: Bool
    let reason: String?
    /// Hermes's `stt.provider`, such as "local-parakeet", or nil when Hermes picks one itself.
    let provider: String?
    /// How the last stretch went since the bridge started. Only a check says; nil before any.
    var worked: Bool?
}

struct DictationResult: Decodable, Sendable { let text: String }

struct BridgeStatus: Decodable, Sendable {
    struct Hermes: Decodable, Sendable {
        let version: String?
        let compatible: Bool
        let problem: String?
    }

    let push: Bool
    /// Missing from bridges older than this app.
    var hermes: Hermes?
    /// "mac" or "linux". Missing from a bridge older than Linux support, which is on a Mac.
    var platform: String?
}

/// One live turn event from the Mac bridge.
struct LiveEvent: Decodable, Sendable {
    let type: String
    let text: String?
    let tool: String?
    let detail: String?
}

struct BotSummary: Codable, Equatable, Sendable {
    var preview: String
    var date: Date?
    var isUnread = false
    var isHandoff = false
    /// The latest message is the bot's, so a long one gets a summary on the row. Optional, for saved summaries.
    var fromBot: Bool?
}

struct GroupRoom: Decodable, Identifiable, Hashable, Sendable {
    let id: String
    let name: String
    let members: [String]
    let updated: Double?
}

struct GroupList: Decodable, Sendable { let groups: [GroupRoom] }

struct GroupEvent: Decodable, Identifiable, Sendable {
    let seq: Int
    let kind: String
    let actor: String?
    let member: String?
    let text: String?
    var id: Int { seq }
}

struct GroupLog: Decodable, Sendable { let events: [GroupEvent] }
struct UploadResult: Decodable, Sendable { let path: String }

struct SessionInfo: Decodable, Sendable {
    let id: String
    let source: String?
    let title: String?
    let preview: String?
    let messageCount: Int?
    let lastActive: Double?
    let startedAt: Double?
    let inputTokens: Int?
    let outputTokens: Int?
    let estimatedCostUsd: Double?

    enum CodingKeys: String, CodingKey {
        case id, source, title, preview
        case messageCount = "message_count"
        case lastActive = "last_active"
        case startedAt = "started_at"
        case inputTokens = "input_tokens"
        case outputTokens = "output_tokens"
        case estimatedCostUsd = "estimated_cost_usd"
    }
}

struct SessionList: Decodable, Sendable { let data: [SessionInfo] }
struct SessionEnvelope: Decodable, Sendable { let session: SessionInfo }

/// Written back out only for the chat's cache on the phone, after a reload that fetched just the newest rows.
struct TranscriptMessage: Codable, Sendable {
    let id: String
    let role: String
    let content: String
    let toolName: String?
    let timestamp: Double?
    let displayKind: String?
    let toolCalls: [ToolCall]

    enum CodingKeys: String, CodingKey {
        case id, role, content, timestamp
        case toolName = "tool_name"
        case displayKind = "display_kind"
        case toolCalls = "tool_calls"
    }

    struct ToolCall: Codable, Sendable {
        struct Function: Codable, Sendable {
            let name: String?
            let arguments: String?
        }
        let function: Function?
    }

    private struct Part: Decodable { let text: String? }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        if let number = try? container.decode(Int.self, forKey: .id) {
            id = String(number)
        } else {
            id = (try? container.decode(String.self, forKey: .id)) ?? UUID().uuidString
        }
        role = try container.decode(String.self, forKey: .role)
        toolName = try? container.decodeIfPresent(String.self, forKey: .toolName)
        timestamp = try? container.decodeIfPresent(Double.self, forKey: .timestamp)
        displayKind = try? container.decodeIfPresent(String.self, forKey: .displayKind)
        toolCalls = ((try? container.decodeIfPresent([ToolCall].self, forKey: .toolCalls)) ?? nil) ?? []
        if let text = try? container.decodeIfPresent(String.self, forKey: .content) {
            content = text
        } else if let parts = try? container.decodeIfPresent([Part].self, forKey: .content) {
            content = parts.compactMap(\.text).joined(separator: "\n")
        } else {
            content = ""
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(role, forKey: .role)
        try container.encode(content, forKey: .content)
        try container.encodeIfPresent(toolName, forKey: .toolName)
        try container.encodeIfPresent(timestamp, forKey: .timestamp)
        try container.encodeIfPresent(displayKind, forKey: .displayKind)
        try container.encode(toolCalls, forKey: .toolCalls)
    }
}

struct TranscriptPage: Codable, Sendable { let data: [TranscriptMessage] }
struct RunCreated: Decodable, Sendable {
    let runId: String
    enum CodingKeys: String, CodingKey { case runId = "run_id" }
}

/// One frame from `GET /v1/runs/{id}/events`. `error` is a Bool on tools and text on failures.
struct RunEvent: Decodable, Sendable {
    let event: String
    let delta: String?
    let text: String?
    let alreadyStreamed: Bool?
    let tool: String?
    let preview: String?
    let output: String?
    /// On the last event: a steer that came too late for the turn, which nothing has answered.
    let pendingSteer: String?
    let failed: Bool
    let errorText: String?
    let command: String?
    let description: String?
    let choices: [String]?

    enum CodingKeys: String, CodingKey {
        case event, delta, text, tool, preview, output, error, command, description, choices
        case alreadyStreamed = "already_streamed"
        case pendingSteer = "pending_steer"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        event = try container.decode(String.self, forKey: .event)
        delta = try? container.decodeIfPresent(String.self, forKey: .delta)
        text = try? container.decodeIfPresent(String.self, forKey: .text)
        alreadyStreamed = try? container.decodeIfPresent(Bool.self, forKey: .alreadyStreamed)
        tool = try? container.decodeIfPresent(String.self, forKey: .tool)
        preview = try? container.decodeIfPresent(String.self, forKey: .preview)
        output = try? container.decodeIfPresent(String.self, forKey: .output)
        pendingSteer = try? container.decodeIfPresent(String.self, forKey: .pendingSteer)
        command = try? container.decodeIfPresent(String.self, forKey: .command)
        description = try? container.decodeIfPresent(String.self, forKey: .description)
        choices = try? container.decodeIfPresent([String].self, forKey: .choices)
        if let flag = try? container.decodeIfPresent(Bool.self, forKey: .error) {
            failed = flag
            errorText = nil
        } else {
            errorText = try? container.decodeIfPresent(String.self, forKey: .error)
            failed = errorText != nil
        }
    }
}

/// An approval or clarify prompt from a run's `pending_controls`.
struct PendingControl: Decodable, Identifiable, Equatable, Sendable {
    let kind: String
    let promptId: String
    let executionGeneration: Int
    let command: String?
    let description: String?
    let question: String?
    let choices: [String]
    let multiSelect: Bool
    /// Several jobs a bot asks to schedule at once, to choose from. See `ProposedJob`.
    let jobs: [ProposedJob]
    /// It lists jobs this build can't read, so they can't be shown and mustn't be allowed.
    let jobsUnreadable: Bool

    var id: String { promptId }

    enum CodingKeys: String, CodingKey {
        case kind, command, description, question, choices, jobs
        case promptId = "prompt_id"
        case executionGeneration = "execution_generation"
        case multiSelect = "multi_select"
    }

    init(kind: String, promptId: String, executionGeneration: Int, command: String? = nil,
         description: String? = nil, question: String? = nil, choices: [String], multiSelect: Bool = false, jobs: [ProposedJob] = []) {
        self.kind = kind
        self.promptId = promptId
        self.executionGeneration = executionGeneration
        self.command = command
        self.description = description
        self.question = question
        self.choices = choices
        self.multiSelect = multiSelect
        self.jobs = jobs
        jobsUnreadable = false
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        kind = try container.decode(String.self, forKey: .kind)
        promptId = try container.decode(String.self, forKey: .promptId)
        executionGeneration = try container.decode(Int.self, forKey: .executionGeneration)
        command = try? container.decodeIfPresent(String.self, forKey: .command)
        description = try? container.decodeIfPresent(String.self, forKey: .description)
        question = try? container.decodeIfPresent(String.self, forKey: .question)
        choices = (try? container.decodeIfPresent([String].self, forKey: .choices)) ?? []
        multiSelect = ((try? container.decodeIfPresent(Bool.self, forKey: .multiSelect)) ?? nil) ?? false
        let listed = container.contains(.jobs) && (try? container.decodeNil(forKey: .jobs)) != true
        let found = listed ? try? container.decode([ProposedJob].self, forKey: .jobs) : []
        // Two with one number couldn't be told apart in the answer.
        let readable = found.map { Set($0.map(\.index)).count == $0.count } ?? false
        jobs = readable ? found ?? [] : []
        jobsUnreadable = !readable
    }
}

struct RunStatus: Decodable, Sendable {
    let status: String
    let output: String?
    let pendingControls: [PendingControl]?
    /// A steer that came too late for the turn, as on the run's last event.
    let pendingSteer: String?

    enum CodingKeys: String, CodingKey {
        case status, output
        case pendingSteer = "pending_steer"
        case pendingControls = "pending_controls"
    }

    var isTerminal: Bool { ["completed", "failed", "cancelled", "interrupted"].contains(status) }
}

struct Toolset: Decodable, Identifiable, Sendable {
    let name: String
    let label: String?
    let description: String?
    let enabled: Bool
    let configured: Bool
    let tools: [String]?
    var id: String { name }
}

struct ToolsetList: Decodable, Sendable { let data: [Toolset] }

struct Skill: Decodable, Identifiable, Sendable {
    let name: String
    let description: String?
    let category: String?
    var id: String { name }
}

struct Job: Decodable, Identifiable, Sendable {
    let id: String
    let name: String?
    let scheduleDisplay: String?
    let enabled: Bool?
    let state: String?
    let nextRunAt: String?
    let lastStatus: String?
    /// What the routine tells the bot. Absent from older Hermes versions.
    var prompt: String? = nil
    var schedule: Schedule? = nil
    var lastRunAt: String? = nil
    var lastError: String? = nil
    /// Where its result goes: "bot-chat" puts it in the bot's chat, which notifies; "local" keeps it in Hermes only.
    @CommaSeparated var deliver: String? = nil
    var `repeat`: Repeat? = nil
    /// The run going on right now. Nil when there's none, or from an older Hermes.
    var liveExecution: Live? = nil

    /// Read loosely, like `Repeat`.
    struct Live: Decodable, Sendable {
        var began: Date?

        private enum CodingKeys: String, CodingKey { case began = "claimed_at" }

        init(from decoder: Decoder) throws {
            began = (try? decoder.container(keyedBy: CodingKeys.self))
                .flatMap { try? $0.decodeIfPresent(String.self, forKey: .began) }.flatMap(RoutineSchedule.date)
        }
    }

    /// How many times it runs. Hermes leaves `times` empty for one that never ends.
    struct Repeat: Decodable, Sendable {
        var times: Int? = nil

        private enum CodingKeys: String, CodingKey { case times }

        init(times: Int? = nil) { self.times = times }

        /// Read loosely: a shape this app doesn't know must not lose the whole list of routines.
        init(from decoder: Decoder) throws {
            times = (try? decoder.container(keyedBy: CodingKeys.self))
                .flatMap { try? $0.decodeIfPresent(Int.self, forKey: .times) }
        }
    }

    /// Repeats with no end, so its results arrive quietly. One with an end is a check somebody asked for.
    var keepsRunning: Bool { schedule?.kind != "once" && (self.repeat?.times ?? 0) == 0 }

    /// How Hermes stores when it runs: a cron line, a repeat in minutes, or one date.
    struct Schedule: Decodable, Sendable {
        var kind: String? = nil
        var expr: String? = nil
        var minutes: Int? = nil
        var run_at: String? = nil
        var display: String? = nil
    }

    /// "Sundays at 6:00 PM" where Hermes would show `0 18 * * 0`.
    var scheduleWords: String? {
        RoutineSchedule.describe(kind: schedule?.kind, expr: schedule?.expr, minutes: schedule?.minutes,
                                 runAt: schedule?.run_at, display: schedule?.display ?? scheduleDisplay)
    }

    /// What to put in the editor: the cron line when there is one, else whatever Hermes shows.
    var scheduleText: String { schedule?.expr ?? schedule?.display ?? scheduleDisplay ?? "" }

    var nextRun: Date? { nextRunAt.flatMap(RoutineSchedule.date) }
    var lastRun: Date? { lastRunAt.flatMap(RoutineSchedule.date) }
    var failed: Bool { !(lastStatus ?? "ok").lowercased().hasPrefix("ok") && lastStatus != nil }

    enum CodingKeys: String, CodingKey {
        case id, name, enabled, state, prompt, schedule, deliver, `repeat`
        case lastRunAt = "last_run_at"
        case liveExecution = "live_execution"
        case lastError = "last_error"
        case scheduleDisplay = "schedule_display"
        case nextRunAt = "next_run_at"
        case lastStatus = "last_status"
    }

    var isPaused: Bool { state == "paused" || enabled == false }

    /// Where its results go instead of its own bot's chat, for a sentence such as "Its results go to Telegram."
    /// Nil when they already reach that chat. Hermes takes several places, with commas between them.
    func resultsElsewhere(bot profile: String, botName: (String) -> String) -> String? {
        let places = (deliver ?? "").split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        let named = (places.isEmpty ? ["local"] : places).map { place -> String? in
            let parts = place.split(separator: ":", maxSplits: 1).map(String.init)
            let detail = parts.count > 1 ? parts[1].trimmingCharacters(in: .whitespaces) : ""
            switch parts[0].lowercased() {
            case "bot-chat": return detail.isEmpty || detail.lowercased() == profile.lowercased() ? nil : "\(botName(detail))'s chat"
            case "local": return "Hermes's own records, not a chat"
            case "origin": return "the chat it was set up in"
            case "room": return "a group chat"
            case "all": return "every app Hermes is connected to"
            case let app: return app.capitalized
            }
        }
        return named.contains(nil) ? nil : ListFormatter.localizedString(byJoining: named.compactMap { $0 })
    }
}

struct JobList: Decodable, Sendable { let jobs: [Job] }

struct Capabilities: Decodable, Sendable {
    let model: String?
}

/// Pasted into the app to pair one or more profiles at once.
/// What someone sends the bot they already use, on Telegram, the terminal or anywhere else.
enum SetupPrompt {
    static let text = """
    Please connect the Hermit app to this Hermes. Run these on this Mac:

    hermes plugins install ellingtonsp/hermit-bridge --enable
    hermes hermit setup --yes

    Tell me before you run them, and stop if anything needs me. If the plugin is already installed, carry on with setup. \
    If setup reports something MISSING or fails, stop and explain it. Don't work around it or create a code another way. \
    Setup may end by restarting the gateway, which takes every bot offline for a few minutes and may interrupt you, so send me its Address and Code as soon as it prints them. \
    Never show me or anyone an API key or the contents of a .env file.
    """
}

/// Pulls the address and code out of whatever the bot replied, so people can paste the whole message.
enum SetupReply {
    nonisolated static func find(in text: String) -> (address: String?, code: String?) {
        let link = /https?:\/\/[^\s`"'<>()\[\]*]+/
        // The line setup labels comes first, then a Tailscale name, so a link elsewhere in the reply is never
        // mistaken for the Mac and sent the code.
        let labelled = text.split(whereSeparator: \.isNewline)
            .first { $0.localizedCaseInsensitiveContains("address") && $0.contains(link) }
            .flatMap { $0.firstMatch(of: link) }.map { String($0.output) }
        let links = text.matches(of: link).map { String($0.output) }
        let url = labelled ?? links.first { URL(string: $0)?.host()?.hasSuffix(".ts.net") == true } ?? links.first
        var rest = text
        for found in links { rest = rest.replacingOccurrences(of: found, with: " ") }
        let code = rest.firstMatch(of: /\b[2-9A-HJKMNP-Z]{4}-[2-9A-HJKMNP-Z]{4}\b/).map { String($0.output) }
        return (url.map(address), code)
    }

    /// A Tailscale name can only be reached from the owner's own devices. Anything else gets a second look.
    nonisolated static func isTailscale(_ address: String) -> Bool {
        URL(string: address)?.host()?.hasSuffix(".ts.net") == true
    }

    nonisolated static func host(_ address: String) -> String {
        URL(string: address)?.host() ?? address
    }

    /// Tidies a typed or pasted address. Hermit's setup always uses 8444 on a Tailscale name.
    nonisolated static func address(_ raw: String) -> String {
        var root = raw.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ".,;:")))
        while root.hasSuffix("/") { root.removeLast() }
        if !root.contains("://") { root = "https://" + root }
        if let parts = URLComponents(string: root), parts.scheme == "https", parts.port == nil, parts.path.isEmpty,
           parts.host?.hasSuffix(".ts.net") == true {
            root += ":8444"
        }
        return root
    }
}

/// Says what to do about a failed pairing, since most people hit this before anything else works.
enum PairingHelp {
    static func message(for error: Error) -> String {
        if let api = error as? APIError {
            if api.status == 401 || api.status == 403 { return "That code didn't work or has expired. Codes last 10 minutes. Ask your bot to run Hermit's setup again for a new one." }
            if api.status == 404 { return "Something answered at that address, but not Hermit. Check it against your bot's reply, or ask your bot to run Hermit's setup again." }
            if api.status >= 500 { return "Hermes isn't responding on your \(Host.name). Check that its gateway is running." }
            return api.message
        }
        if error is URLError { return "Couldn't reach your \(Host.name). Check that Tailscale is on, on both devices, and that your \(Host.name) is awake." }
        if error is DecodingError { return message(for: APIError(status: 404, message: "")) }
        return error.localizedDescription
    }
}

/// The devices that hold a key of their own on the Mac.
struct DeviceKeys: Decodable, Equatable, Sendable {
    struct Device: Decodable, Equatable, Identifiable, Sendable {
        let id: String
        let name: String?
        let made: Double?
        let seen: Double?
        /// The one asking.
        let this: Bool
        /// Allowed to open the terminal.
        var terminal: Bool?
        /// Allowed the screen, bot browser, saved logins and turning on what Hermit watches. The terminal brings it.
        var computer: Bool?
        /// Allowed to send mail and invites as the owner. The terminal and the computer bring it.
        var mail: Bool?

        /// The stronger permission that brings this one, which then can't be taken away by itself.
        var mailIncludedIn: String? { terminal == true ? "Terminal" : computer == true ? "Computer" : nil }
        var computerIncludedIn: String? { terminal == true ? "Terminal" : nil }

        /// A device keeps the terminal, and all it brings, while Terminal is switched off. So it still shows, to take away.
        func showsTerminal(switchedOn: Bool) -> Bool { switchedOn || terminal == true }
    }
    /// True when the Mac refuses the profile keys, so only these devices get in.
    let only: Bool
    let devices: [Device]
    /// When an app last used a key every device shares, and since when the bridge has noted that.
    var sharedSeen: Double?
    var sharedSince: Double?
    /// Whether the device asking may allow the terminal on others, which takes being allowed itself.
    var terminalApproving: Bool?
    /// The same for the computer. Missing from an older bridge, which lets every device with a key use it.
    var computerApproving: Bool?
    /// The same for sending. Missing from an older bridge, which lets any key send.
    var mailApproving: Bool?

    /// Whether anything still needs the shared keys, said beside the switch that refuses them.
    func sharedUse(now: Date = .now) -> String? {
        func ago(_ at: Double) -> String { Date(timeIntervalSince1970: at).formatted(.relative(presentation: .named)) }
        if let sharedSeen {
            return "A device last used the shared keys \(ago(sharedSeen)). If it isn't listed here, it would have to be paired again."
        }
        guard let sharedSince, now.timeIntervalSince1970 - sharedSince > 86_400 else { return nil }
        return "No device has used the shared keys since Hermit began checking \(ago(sharedSince)), so this is safe to turn on."
    }

    /// No device is allowed the terminal and this one can't start it: the first is chosen at the computer.
    var terminalNeedsSetup: Bool {
        terminalApproving != true && !devices.contains { $0.terminal == true }
    }

    /// The same for the computer.
    var computerNeedsSetup: Bool {
        computerApproving == false && !devices.contains { $0.computer == true }
    }

    /// The same for sending.
    var mailNeedsSetup: Bool {
        mailApproving == false && !devices.contains { $0.mail == true }
    }

    static let mailSetupCommand = "hermes hermit setup --mail"
    static let terminalSetupCommand = "hermes hermit setup --terminal"
    static let computerSetupCommand = "hermes hermit setup --computer"
}

struct NewBots: Decodable, Sendable {
    let bots: [PairingCode.Entry]
    var unready: [String]? = nil
}

struct PairingCode: Decodable, Sendable {
    struct Entry: Decodable, Sendable {
        let profile: String
        /// Missing when the pairing came with a key for the device itself, which opens every bot.
        var key: String? = nil
    }
    /// Missing when a device already paired is given its own key, which doesn't change the address.
    var url: String = ""
    let bots: [Entry]
    /// This device's own key, and the name the Mac knows the device by. Absent from an older bridge.
    var token: String? = nil
    var device: String? = nil

    private enum CodingKeys: String, CodingKey { case url, bots, token, device }

    init(url: String, bots: [Entry], token: String? = nil, device: String? = nil) {
        (self.url, self.bots, self.token, self.device) = (url, bots, token, device)
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        url = try values.decodeIfPresent(String.self, forKey: .url) ?? ""
        bots = try values.decode([Entry].self, forKey: .bots)
        token = try values.decodeIfPresent(String.self, forKey: .token)
        device = try values.decodeIfPresent(String.self, forKey: .device)
    }

    static func parse(_ text: String) -> PairingCode? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let data = Data(base64Encoded: trimmed) ?? Data(trimmed.utf8)
        return try? JSONDecoder().decode(PairingCode.self, from: data)
    }
}

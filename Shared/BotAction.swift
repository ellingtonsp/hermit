import AppIntents
import Foundation

/// A bot as widgets and controls list it: from the inbox the app last saved, since they run without the app.
struct WidgetBot: AppEntity {
    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Bot")
    static let defaultQuery = WidgetBotQuery()

    let id: String
    let name: String

    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }

    static var all: [WidgetBot] {
        (InboxSnapshot.load()?.items ?? []).map { WidgetBot(id: $0.profile, name: $0.name) }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }
}

struct WidgetBotQuery: EntityQuery {
    func entities(for identifiers: [String]) async throws -> [WidgetBot] {
        // Still the bot that was picked while Hermit's lock is on, only without its name: "Ask a Bot".
        if WidgetLock.isOn { return identifiers.map { WidgetBot(id: $0, name: "a Bot") } }
        return WidgetBot.all.filter { identifiers.contains($0.id) }
    }
    func suggestedEntities() async throws -> [WidgetBot] { WidgetBot.all }
    func defaultResult() async -> WidgetBot? { WidgetBot.all.first }
}

/// What a widget or a control asks the app to do in a bot's chat, once it's open.
enum BotAction: String, Sendable {
    /// Start dictating a message.
    case dictate
    case call

    private static let key = "botAction"
    /// A request older than this was for another moment, such as one left when the app never opened.
    private static let fresh: TimeInterval = 30

    /// A widget's link: hermit://dictate/<profile> or hermit://call/<profile>.
    func url(profile: String) -> URL { URL(string: "hermit://\(rawValue)/\(profile)") ?? URL(string: "hermit://")! }

    /// Left in the app group, because a control's tap can run in the extension, before the app is up.
    static func leave(_ action: BotAction, profile: String, now: Date = .now) {
        UserDefaults(suiteName: AppIdentity.group)?.set([action.rawValue, profile, String(now.timeIntervalSince1970)], forKey: key)
    }

    /// The request waiting, taken once. With no bot picked its profile is empty.
    static func take(now: Date = .now) -> (action: BotAction, profile: String)? {
        let defaults = UserDefaults(suiteName: AppIdentity.group)
        guard let parts = defaults?.stringArray(forKey: key) else { return nil }
        defaults?.removeObject(forKey: key)
        guard parts.count == 3, let action = BotAction(rawValue: parts[0]),
              let left = Double(parts[2]), abs(now.timeIntervalSince1970 - left) < fresh else { return nil }
        return (action, parts[1])
    }
}

/// A control's tap: opens Hermit at a bot's chat, listening or calling. The app sets `arrived` at launch, so
/// a tap that runs in the app while it's already open is taken straight away.
struct BotActionIntent: AppIntent {
    static let title: LocalizedStringResource = "Talk to a Bot"
    static let isDiscoverable = false
    static let openAppWhenRun = true

    @Parameter(title: "Bot") var profile: String
    @Parameter(title: "Action") var verb: String

    init() {}

    init(_ action: BotAction, profile: String) {
        self.profile = profile
        verb = action.rawValue
    }

    @MainActor static var arrived: (() -> Void)?

    @MainActor
    func perform() async throws -> some IntentResult {
        if let action = BotAction(rawValue: verb) { BotAction.leave(action, profile: profile) }
        Self.arrived?()
        return .result()
    }
}

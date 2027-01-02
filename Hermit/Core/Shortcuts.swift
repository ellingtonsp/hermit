import AppIntents
import SwiftUI
import UserNotifications
#if canImport(WidgetKit)
import WidgetKit
#endif

// MARK: - Widgets

extension AppStore {
    /// Saves what the widgets show and asks them to redraw, only when something changed.
    func publishSnapshot() {
        let items = entries().compactMap { entry -> InboxSnapshot.Item? in
            guard case .bot(let bot) = entry.item, bot.usesBotChat, !entry.hidden else { return nil }
            let shown = entry.onWidgets(preview: summaries[bot.id]?.preview ?? "")
            return InboxSnapshot.Item(profile: bot.profile, name: bot.name, preview: shown.preview,
                                      unread: entry.unread, need: shown.need,
                                      colorHex: Self.hex(AvatarStore.shared.accent(for: bot).fill),
                                      approval: entry.approval(session: bot.sessionId), working: entry.working)
        }
        // Needs first, then unread, keeping the inbox's order within each.
        let ordered = items.filter { $0.need != nil } + items.filter { $0.need == nil && $0.unread > 0 }
            + items.filter { $0.need == nil && $0.unread == 0 }
        // With the lock on, nothing about a bot is left where the widgets read.
        guard InboxSnapshot(items: AppLock.isOn ? [] : ordered, updated: .now).save() else { return }
        Self.redrawWidgets()
    }

    /// The lock was turned on or off, or this is the first launch since widgets followed it.
    func lockChanged() {
        noticesFollowLock()
        guard WidgetLock.isOn != AppLock.isOn else { return }
        WidgetLock.set(AppLock.isOn)
        Pins.share()
        publishSnapshot()
        Self.redrawWidgets()
        LiveActivities.redraw()
    }

    /// Checked on its own, not with the widgets' note: an update can find the lock already on, and a note in the
    /// keychain outlives deleting the app.
    private func noticesFollowLock() {
        guard WidgetLock.hidesNotices != AppLock.isOn else { return }
        WidgetLock.setHidesNotices(AppLock.isOn)
        // Those already showing have names, words and buttons.
        if AppLock.isOn { UNUserNotificationCenter.current().removeAllDeliveredNotifications() }
        // The Mac writes the alert that starts a Live Activity, so it has to be told.
        Task { await liveStartChanged() }
    }

    private static func redrawWidgets() {
        #if canImport(WidgetKit)
        WidgetCenter.shared.reloadAllTimelines()
        #if !targetEnvironment(macCatalyst)
        ControlCenter.shared.reloadAllControls()
        #endif
        #endif
    }

    static func hex(_ color: Color) -> String {
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0
        UIColor(color).getRed(&red, green: &green, blue: &blue, alpha: nil)
        return String(format: "%02X%02X%02X", Int(red * 255), Int(green * 255), Int(blue * 255))
    }
}

// MARK: - Shortcuts and Siri

/// A bot you can pick in Shortcuts.
struct BotEntity: AppEntity {
    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Bot")
    static let defaultQuery = BotQuery()

    let id: String
    let name: String

    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }
}

struct BotQuery: EntityQuery {
    @MainActor
    private func all() -> [BotEntity] {
        AppStore.shared.sortedBots.filter { $0.usesBotChat && $0.hidden != true }
            .map { BotEntity(id: $0.profile, name: $0.name) }
    }

    func entities(for identifiers: [String]) async throws -> [BotEntity] {
        await all().filter { identifiers.contains($0.id) }
    }

    func suggestedEntities() async throws -> [BotEntity] { await all() }
}

/// Opens a bot's chat.
struct OpenBotIntent: AppIntent {
    static let title: LocalizedStringResource = "Open Bot"
    static let description = IntentDescription("Opens a bot's chat in Hermit.")
    static let openAppWhenRun = true

    @Parameter(title: "Bot") var bot: BotEntity

    @MainActor
    func perform() async throws -> some IntentResult {
        AppStore.shared.pendingProfile = bot.id
        return .result()
    }
}

/// Opens a bot's chat and sends it a message, so you see the reply arrive.
struct AskBotIntent: AppIntent {
    static let title: LocalizedStringResource = "Ask Bot"
    static let description = IntentDescription("Sends a message to a bot and opens its chat.")
    static let openAppWhenRun = true

    @Parameter(title: "Bot") var bot: BotEntity
    @Parameter(title: "Message", inputOptions: String.IntentInputOptions(multiline: true)) var message: String

    static var parameterSummary: some ParameterSummary { Summary("Ask \(\.$bot) \(\.$message)") }

    @MainActor
    func perform() async throws -> some IntentResult {
        let text = message.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return .result() }
        AppStore.shared.pendingAsk = PendingAsk(profile: bot.id, text: text)
        AppStore.shared.pendingProfile = bot.id
        return .result()
    }
}

/// Opens a bot's chat and starts a phone call with it, as the call button there does.
struct CallBotIntent: AppIntent {
    static let title: LocalizedStringResource = "Call Bot"
    static let description = IntentDescription("Starts a phone call with a bot in Hermit.")
    static let openAppWhenRun = true

    @Parameter(title: "Bot") var bot: BotEntity

    static var parameterSummary: some ParameterSummary { Summary("Call \(\.$bot)") }

    /// Why this bot can't be called, in words Siri and Shortcuts show. Nil when it can.
    nonisolated static func problem(name: String, callsAllowed: Bool, demo: Bool, inCall: Bool) -> String? {
        if demo { return "Calls aren't part of the demo." }
        if inCall { return "You're already on a call in Hermit." }
        if !callsAllowed { return "Voice calls are off for \(name)." }
        return nil
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        let store = AppStore.shared
        if let problem = Self.problem(name: bot.name, callsAllowed: store.voicePrefs(for: bot.id).calls,
                                      demo: store.isDemo, inCall: CallSession.shared.isActive) {
            throw CallBotProblem(text: problem)
        }
        store.pendingCall = bot.id
        store.pendingProfile = bot.id
        return .result()
    }
}

struct CallBotProblem: Error, CustomLocalizedStringResourceConvertible {
    let text: String
    var localizedStringResource: LocalizedStringResource { "\(text)" }
}

struct PendingAsk: Equatable {
    let profile: String
    let text: String
}

extension AppStore {
    /// Opens a bot's chat listening or calling, as a widget's button or a control asked.
    func act(_ action: BotAction, profile: String) {
        switch action {
        case .dictate: pendingDictation = profile
        case .call: pendingCall = profile
        }
        pendingProfile = profile
    }

    /// What a control left for the app, if anything.
    func takeBotAction() {
        guard let request = BotAction.take() else { return }
        // A control with no bot picked means the first by name, which it can't look up while Hermit's lock is on.
        let first = bots.min { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        if let profile = request.profile.isEmpty ? first?.profile : request.profile { act(request.action, profile: profile) }
    }

    /// Tells Siri the bots' names. Without this it never learns them, and a phrase with a bot's name in
    /// it, such as "Ask Family in Hermit", isn't recognised at all.
    func publishShortcutNames() { HermitShortcuts.updateAppShortcutParameters() }
}

/// Says what's waiting on you, without opening the app.
struct WhatsWaitingIntent: AppIntent {
    static let title: LocalizedStringResource = "What's Waiting"
    static let description = IntentDescription("Says how many things are waiting on you, and the first few. Nothing is answered or approved.")
    /// Names and titles are private, so this phone itself has to be unlocked.
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresLocalDeviceAuthentication

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        let said = await AppStore.shared.sayWaiting()
        try Task.checkCancellation()
        return .result(value: said, dialog: "\(said)")
    }
}

/// Reads today's morning brief, without opening the app.
struct BriefMeIntent: AppIntent {
    static let title: LocalizedStringResource = "Brief Me"
    static let description = IntentDescription("Reads today's morning brief, shortened for listening.")
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresLocalDeviceAuthentication

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        let said = await AppStore.shared.sayBrief()
        try Task.checkCancellation()
        return .result(value: said, dialog: "\(said)")
    }
}

/// An app can have ten of these at most, and every phrase needs the app's name.
struct HermitShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        // Never "Call": Hermit places calls through CallKit, so Siri takes "Call Family in Hermit" for a
        // phone call of its own kind, which Hermit doesn't offer, and answers that it can't be used.
        AppShortcut(intent: CallBotIntent(), phrases: ["Talk to \(\.$bot) in \(.applicationName)", "Talk with \(\.$bot) in \(.applicationName)",
                                                       "Speak to \(\.$bot) in \(.applicationName)",
                                                       "Voice chat with \(\.$bot) in \(.applicationName)",
                                                       "Talk to a bot in \(.applicationName)"],
                    shortTitle: "Call Bot", systemImageName: "phone")
        AppShortcut(intent: AskBotIntent(), phrases: ["Ask a bot in \(.applicationName)", "Ask \(\.$bot) in \(.applicationName)"],
                    shortTitle: "Ask Bot", systemImageName: "bubble.left.and.text.bubble.right")
        AppShortcut(intent: OpenBotIntent(), phrases: ["Open \(\.$bot) in \(.applicationName)"],
                    shortTitle: "Open Bot", systemImageName: "bubble.left")
        AppShortcut(intent: WhatsWaitingIntent(), phrases: ["What's waiting in \(.applicationName)",
                                                            "What's waiting on me in \(.applicationName)",
                                                            "What is waiting in \(.applicationName)",
                                                            "What needs me in \(.applicationName)",
                                                            "Is anything waiting in \(.applicationName)"],
                    shortTitle: "What's Waiting", systemImageName: "hand.raised")
        AppShortcut(intent: BriefMeIntent(), phrases: ["Brief me in \(.applicationName)", "Brief me with \(.applicationName)",
                                                       "Read my brief in \(.applicationName)",
                                                       "Read my morning brief in \(.applicationName)",
                                                       "What's my morning brief in \(.applicationName)"],
                    shortTitle: "Brief Me", systemImageName: "sun.horizon")
    }
}

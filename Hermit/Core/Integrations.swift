import Foundation

/// Every native integration can be turned off, so the app stays comfortable for anyone who installs it.
enum Integrations {
    static let liveActivities = "integration.liveActivities"
    static let calendar = "integration.calendar"
    static let reminders = "integration.reminders"
    /// Read from Apple Health on this device, for Watching. Off until turned on.
    static let health = "integration.health"
    /// Arriving at and leaving places saved on this device, for Watching. Off until turned on.
    static let places = "integration.places"
    static let messagesCompose = "integration.messagesCompose"
    /// Meetings with guests are made in Google Calendar by the Mac, which emails the invitations.
    static let invites = "integration.invites"
    /// Files a bot mentions become links that open from the Mac.
    static let files = "integration.files"
    /// Enforced on the Mac by the hermes-cards plugin, so these start off.
    static let messagesRead = "integration.messagesRead"
    static let notes = "integration.notes"
    /// Shells and ssh or mosh connections, run from the Mac. Off until turned on, and enforced there.
    static let terminal = "integration.terminal"
    /// Card buttons that run a bot's connector tool directly, such as marking a Notion page done. Off until
    /// turned on, and enforced on the Mac by the hermes-cards plugin.
    static let cardActions = "integration.cardActions"
    /// The bots' shared browser in the Mac's sandbox, kept running by the bridge. Off until turned on.
    static let botBrowser = "integration.botBrowser"
    /// The computer's own screen, watched and used from the app. Off until turned on, and enforced on the
    /// computer, which also needs its own permission for it.
    static let macScreen = "integration.macScreen"
    /// An Android phone that runs on the computer, for the bots chosen there. Off until turned on, and
    /// enforced on the computer.
    static let androidPhone = "integration.androidPhone"
    /// Sign-ins in the bot browser filled from the password manager Hermes uses, picked here by name. On by
    /// default; the computer refuses them while it's off.
    static let browserLogins = "integration.browserLogins"
    /// Calls heard and spoken on the Mac, with Hermes's own voice and a model there. On by default, and the
    /// Mac refuses them while it's off.
    static let macCalls = "integration.macCalls"
    /// Dictation written out by Hermes's speech-to-text on the Mac. On by default, and enforced there too.
    static let macDictation = "integration.macDictation"
    /// What you dictated, read again by the model calls use on the Mac once you stop. On by default, and the
    /// Mac refuses it while it's off.
    static let dictationTidy = "integration.dictationTidy"
    /// Cards about the same thing, such as a trip or a deal, link to one page with everything about it from
    /// every bot and from Tidings. A preview, off until turned on; the Mac answers only while it's on.
    static let subjects = "integration.subjects"
    /// While a bot works, a card button that asks for work runs in a short helper session of its own and reports
    /// back, so a stack of cards can be cleared at once. On by default; the Mac refuses helpers while it's off.
    static let cardHelpers = "integration.cardHelpers"
    /// In an area that asks for it, bots prepare what's open on your side (drafts, CRM changes, invites) for
    /// you to approve. On by default; each area also has to turn it on. The Mac checks it before asking a bot.
    static let prepareWork = "integration.prepareWork"
    /// Projects in Focus and Active are read again each morning, and by day after something new comes in, so
    /// their pages are ready before they're opened. On by default; the Mac checks it before each one.
    static let pageRefresh = "integration.pageRefresh"
    /// Each project's page leads with one thing to do next, and other ways to go, done with a tap. On by default;
    /// the Mac proposes nothing while it's off.
    static let nextStep = "integration.nextStep"
    /// After a reply, the empty box suggests what you might send next. On by default, with a switch for each bot
    /// too; the Mac writes none while it's off.
    static let nextMessage = "integration.nextMessage"
    /// The computer installs new versions of Hermit's plugin by itself, once no bot is working and the app isn't in
    /// use. Off until turned on, and done on the computer.
    static let autoUpdate = "integration.autoUpdate"

    /// Bots are asked to show numbers, lists and finished work as cards with buttons for next steps, not only
    /// drafts and questions. On by default; the plugin on the Mac leaves the request out while it's off.
    static let infoCards = "integration.infoCards"

    /// What only a Mac running Hermes has. Integrations and Get more both ask, so neither offers what the other can't.
    static var offersScreen: Bool { Host.isMac }
    /// Setting up the phone takes a device's own key. A device on a shared key can still switch it off while it's on.
    static func offersAndroid(hasDeviceKey: Bool, isOn: Bool) -> Bool { Host.isMac && (hasDeviceKey || isOn) }

    static func isOn(_ key: String, default value: Bool) -> Bool {
        UserDefaults.standard.object(forKey: key) as? Bool ?? value
    }

    /// The Mac's switches that share a saved setting here: the Mac's name, the setting, and how it starts.
    private static let shared: [(name: String, key: String, standard: Bool)] = [
        ("messagesRead", messagesRead, false), ("notes", notes, false), ("terminal", terminal, false),
        ("cardActions", cardActions, false), ("macCalls", macCalls, true),
        ("macDictation", macDictation, true), ("dictationTidy", dictationTidy, true),
        ("botBrowser", botBrowser, false), ("macScreen", macScreen, false), ("androidPhone", androidPhone, false),
        ("browserLogins", browserLogins, true),
        ("subjects", subjects, false),
        ("cardHelpers", cardHelpers, true), ("prepareWork", prepareWork, true),
        ("infoCards", infoCards, true), ("pageRefresh", pageRefresh, true),
        ("nextStep", nextStep, true), ("nextMessage", nextMessage, true),
        ("autoUpdate", autoUpdate, false),
    ]

    /// Puts a switch back to off, after the Mac refused to turn it on.
    static func turnOff(_ name: String) {
        if name == "recaps" { UserDefaults.standard.set(0, forKey: Recap.afterKey) }
        if let key = shared.first(where: { $0.name == name })?.key { UserDefaults.standard.set(false, forKey: key) }
    }

    /// The Mac decides what bots may reach, so it needs to hear about changes.
    static var macSettings: [String: Bool] {
        // Summaries are written on the Mac from a chat's text, so the Mac refuses them while this is off.
        ["messagesRead": isOn(messagesRead, default: false), "notes": isOn(notes, default: false),
         "terminal": isOn(terminal, default: false), "cardActions": isOn(cardActions, default: false), "recaps": Recap.isOn,
         "macCalls": isOn(macCalls, default: true), "macDictation": isOn(macDictation, default: true),
         "dictationTidy": isOn(dictationTidy, default: true), "botBrowser": isOn(botBrowser, default: false),
         "macScreen": isOn(macScreen, default: false), "androidPhone": isOn(androidPhone, default: false),
         "browserLogins": isOn(browserLogins, default: true),
         "subjects": isOn(subjects, default: false), "cardHelpers": isOn(cardHelpers, default: true),
         "prepareWork": isOn(prepareWork, default: true), "infoCards": isOn(infoCards, default: true),
         "pageRefresh": isOn(pageRefresh, default: true), "nextStep": isOn(nextStep, default: true),
         "nextMessage": isOn(nextMessage, default: true), "autoUpdate": isOn(autoUpdate, default: false)]
    }

    /// Takes the Mac's switches as they stand, so a change made on another device shows here too.
    static func adopt(_ held: [String: Bool]) {
        for (name, key, standard) in shared {
            if let value = held[name], value != isOn(key, default: standard) { UserDefaults.standard.set(value, forKey: key) }
        }
    }

    static func isOn(_ key: String) -> Bool {
        UserDefaults.standard.object(forKey: key) as? Bool ?? true
    }
}

import Foundation
import SwiftUI

/// Tips about parts of Hermit you aren't using yet, shown at the top of Tidings. They're worked out here, from
/// this device's own settings, so they need no bots chosen and no model run. Each is dismissed for good, or
/// until later, by this device.
enum Tips {
    enum Destination: Equatable {
        case settings(SettingsPage), tidingsSettings, terminal
    }

    struct Tip: Identifiable, Equatable {
        let id: String
        let symbol: String
        let tint: Color
        let title: String
        let text: String
        /// The button, and where it goes. A tip with none only explains.
        var button: String?
        var destination: Destination?

        static func == (lhs: Tip, rhs: Tip) -> Bool { lhs.id == rhs.id }
    }

    /// How many show at once, so the feed stays the feed.
    static let shown = 2
    /// How long Remind Me Later waits.
    static let later: TimeInterval = 14 * 24 * 3600

    private static let neverKey = "tips.never"
    private static let laterKey = "tips.later"

    /// Every tip that applies to how this device is set up, most useful first, before dismissals.
    @MainActor
    static func candidates(store: AppStore) -> [Tip] {
        let defaults = UserDefaults.standard
        let tidings = store.tidings
        var tips: [Tip] = []
        if tidings?.on == true, tidings?.allowed.isEmpty == true {
            tips.append(Tip(id: "tidings.bots", symbol: "sparkles", tint: .yellow, title: "Choose what Tidings reads",
                            text: "Pick the bots whose chats Tidings may read, and it'll bring you what needs you, twice a day unless you change it.",
                            button: "Choose Bots", destination: .tidingsSettings))
        }
        if !store.hasDeviceKey, !store.isDemo {
            tips.append(Tip(id: "device.key", symbol: "key.fill", tint: .orange, title: "Give this \(Device.name) its own key",
                            text: "Then it can be shut out by itself if it's ever lost, and it can use the terminal.",
                            button: "Open Devices", destination: .settings(.devices)))
        }
        if store.hasDeviceKey, !Integrations.isOn(Integrations.terminal, default: false) {
            tips.append(Tip(id: "terminal", symbol: "apple.terminal.fill", tint: .green, title: "A terminal in your pocket",
                            text: "Open a shell on your \(Host.name), or SSH and Mosh to your servers, and it keeps running while you're away.",
                            button: "Open Integrations", destination: .settings(.integrations)))
        }
        let pillsUsed = store.bots.contains { SessionPills.choice($0) == true }
        if !pillsUsed, store.bots.contains(where: \.usesBotChat) {
            tips.append(Tip(id: "sessions", symbol: "rectangle.stack.fill", tint: .teal, title: "Keep sessions at hand",
                            text: "In a chat's ⋯ menu, turn on Sessions to see your recent ones, New and More, right under the status bar."))
        }
        if store.overview?.on == false {
            tips.append(Tip(id: "inbox.summary", symbol: "text.line.first.and.arrowtriangle.forward", tint: .purple,
                            title: "Your inbox in a line",
                            text: "A short summary above the search field says what matters across your bots.",
                            button: "Open Summaries", destination: .settings(.summaries)))
        }
        if !Integrations.isOn(Integrations.calendar) || !Integrations.isOn(Integrations.reminders) {
            tips.append(Tip(id: "calendar", symbol: "calendar.badge.plus", tint: .red, title: "Cards that add to your calendar",
                            text: "Let bots' cards add events and reminders, and check them for clashes before you say yes.",
                            button: "Open Integrations", destination: .settings(.integrations)))
        }
        // A Mac has no Live Activities, so its Settings has no switch for them.
        if !Device.isMac, !Integrations.isOn(Integrations.liveActivities) {
            tips.append(Tip(id: "live", symbol: "iphone.badge.play", tint: .blue, title: "Watch bots work from the Lock Screen",
                            text: "Live Activities show a bot working in the Dynamic Island, so you can put the phone down.",
                            button: "Open Settings", destination: .settings(.liveActivities)))
        }
        if Integrations.isOn(Integrations.terminal, default: false), store.hasDeviceKey,
           !defaults.bool(forKey: TerminalStore.faceIDKey) {
            tips.append(Tip(id: "terminal.faceid", symbol: "lock.fill", tint: .green, title: "Lock the terminal",
                            text: "Ask for \(SettingsView.unlockName) before the terminal shows, so \(Device.name == "iPhone" || Device.name == "iPad" ? "an" : "a") \(Device.name) left unlocked doesn't open your \(Host.name).",
                            button: "Open Integrations", destination: .settings(.integrations)))
        }
        if let tidings, tidings.on, !tidings.allowed.isEmpty, !tidings.calendar, Integrations.isOn(Integrations.calendar) {
            tips.append(Tip(id: "tidings.calendar", symbol: "calendar", tint: .yellow, title: "Let Tidings see your calendar",
                            text: "With your next two weeks in view, Tidings can warn you about clashes and get you ready for what's coming.",
                            button: "Open Tidings Settings", destination: .tidingsSettings))
        }
        return tips
    }

    /// What to show now: the first few that apply and haven't been dismissed.
    @MainActor
    static func due(store: AppStore, now: Date = .now) -> [Tip] {
        Array(candidates(store: store).filter { !isDismissed($0.id, now: now) }.prefix(shown))
    }

    static func isDismissed(_ id: String, now: Date = .now) -> Bool {
        let defaults = UserDefaults.standard
        if (defaults.stringArray(forKey: neverKey) ?? []).contains(id) { return true }
        let until = (defaults.dictionary(forKey: laterKey) as? [String: Double])?[id] ?? 0
        return now.timeIntervalSince1970 < until
    }

    static func neverShow(_ id: String) {
        let defaults = UserDefaults.standard
        defaults.set(Array(Set(defaults.stringArray(forKey: neverKey) ?? []).union([id])), forKey: neverKey)
    }

    static func remindLater(_ id: String, now: Date = .now) {
        let defaults = UserDefaults.standard
        var later = defaults.dictionary(forKey: laterKey) as? [String: Double] ?? [:]
        later[id] = now.timeIntervalSince1970 + Self.later
        defaults.set(later, forKey: laterKey)
    }
}

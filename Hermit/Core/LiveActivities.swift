import ActivityKit
import SwiftUI
import UIKit

#if targetEnvironment(macCatalyst)
/// The Mac has no Live Activities, so these do nothing there.
@MainActor
enum LiveActivities {
    static func start(bot: Bot, api: HermesAPI) {}
    static func chatSeen(session: String?) {}
    static func endAll() {}
}
#else
/// Starts a bot's Live Activity when you send a message. iOS only lets the app start one while it's
/// open, so after that the bridge updates it over push, even if the app is closed.
@MainActor
enum LiveActivities {
    static func start(bot: Bot, api: HermesAPI) {
        guard Integrations.isOn(Integrations.liveActivities), bot.usesBotChat, let session = bot.sessionId,
              ActivityAuthorizationInfo().areActivitiesEnabled,
              !Activity<BotActivityAttributes>.activities.contains(where: { $0.attributes.session == session }) else { return }
        let attributes = BotActivityAttributes(profile: bot.profile, session: session, botName: bot.name,
                                               colorHex: hex(AvatarStore.shared.accent(for: bot).fill), started: .now)
        let state = BotActivityAttributes.ContentState(phase: .working, status: "Thinking", icon: ActivityIcon.thinking)
        guard let activity = try? Activity.request(attributes: attributes, content: .init(state: state, staleDate: nil),
                                                   pushType: .token) else { return }
        Task {
            for await token in activity.pushTokenUpdates {
                let text = token.map { String(format: "%02x", $0) }.joined()
                try? await api.registerLiveActivity(session: session, token: text)
            }
        }
    }

    /// With the chat open you've seen everything, so nothing needs to stay on screen. Otherwise the
    /// bridge decides, because a reply may have left a question on the activity.
    static func chatSeen(session: String?) {
        guard let session else { return }
        Task { await close(session: session, state: nil, dismissal: .immediate) }
    }

    static func endAll() {
        Task { await close(session: nil, state: nil, dismissal: .immediate) }
    }

    /// Off the main actor, because ActivityKit's `Activity` isn't Sendable.
    private nonisolated static func close(session: String?, state: BotActivityAttributes.ContentState?,
                                          dismissal: ActivityUIDismissalPolicy) async {
        for activity in Activity<BotActivityAttributes>.activities where session == nil || activity.attributes.session == session {
            await activity.end(state.map { .init(state: $0, staleDate: nil) }, dismissalPolicy: dismissal)
        }
    }

    private static func hex(_ color: Color) -> String {
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0
        UIColor(color).getRed(&red, green: &green, blue: &blue, alpha: nil)
        return String(format: "%02X%02X%02X", Int(red * 255), Int(green * 255), Int(blue * 255))
    }
}

#endif

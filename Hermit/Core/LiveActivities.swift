import ActivityKit
import SwiftUI
import UIKit
import WidgetKit

#if targetEnvironment(macCatalyst)
/// The Mac has no Live Activities, so these do nothing there.
@MainActor
enum LiveActivities {
    static func start(bot: Bot, api: HermesAPI) {}
    static func listen() {}
    static var startToken: String? { nil }
    static func chatSeen(session: String?) {}
    static func endAll() {}
    static func redraw() {}
}
#else
/// Starts a bot's Live Activity when you send a message. iOS only lets the app start one while it's
/// open, so after that the bridge updates it over push, even if the app is closed. A turn begun away from
/// the app, such as a reply typed on a notification, is started by the Mac with the token from `listen`.
@MainActor
enum LiveActivities {
    private static let tokenKey = "liveStartToken"
    /// Activities whose push tokens are already being sent to the Mac.
    private static var followed: Set<String> = []

    /// What the Mac starts an activity here with. Nil while Live Activities are off, so it starts none.
    static var startToken: String? {
        Integrations.isOn(Integrations.liveActivities) ? UserDefaults.standard.string(forKey: tokenKey) : nil
    }

    static func start(bot: Bot, api: HermesAPI) {
        guard Integrations.isOn(Integrations.liveActivities), bot.usesBotChat, let session = bot.sessionId,
              ActivityAuthorizationInfo().areActivitiesEnabled,
              !Activity<BotActivityAttributes>.activities.contains(where: { $0.attributes.session == session }) else { return }
        let attributes = BotActivityAttributes(profile: bot.profile, session: session, botName: bot.name,
                                               colorHex: hex(AvatarStore.shared.accent(for: bot).fill), started: .now)
        let state = BotActivityAttributes.ContentState(phase: .working, status: "Thinking", icon: ActivityIcon.thinking)
        guard let activity = try? Activity.request(attributes: attributes, content: .init(state: state, staleDate: nil),
                                                   pushType: .token) else { return }
        followed.insert(activity.id)
        Task {
            for await token in activity.pushTokenUpdates {
                let text = token.map { String(format: "%02x", $0) }.joined()
                try? await api.registerLiveActivity(session: session, token: text)
            }
        }
    }

    /// Run at launch, including a launch in the background: iOS wakes the app when the Mac starts an activity,
    /// to hand over the token its updates go to.
    static func listen() {
        AnswerApprovalIntent.answer = { intent in await answer(intent) }
        Task {
            for await token in Activity<BotActivityAttributes>.pushToStartTokenUpdates {
                let text = token.map { String(format: "%02x", $0) }.joined()
                guard text != UserDefaults.standard.string(forKey: tokenKey) else { continue }
                UserDefaults.standard.set(text, forKey: tokenKey)
                await AppStore.shared.liveStartChanged()
            }
        }
        Task {
            for await activity in Activity<BotActivityAttributes>.activityUpdates {
                let id = activity.id, session = activity.attributes.session
                if activity.attributes.colorHex.isEmpty, await endIfDoubled(id: id, session: session) { continue }
                follow(id: id, profile: activity.attributes.profile, session: session, tokens: activity.pushTokenUpdates)
            }
        }
    }

    /// The Mac waits before starting one, but a slow connection can still leave the app's own beside it.
    /// Off the main actor, because `Activity` isn't Sendable.
    private nonisolated static func endIfDoubled(id: String, session: String) async -> Bool {
        let all = Activity<BotActivityAttributes>.activities
        guard all.contains(where: { $0.id != id && $0.attributes.session == session }) else { return false }
        for activity in all where activity.id == id { await activity.end(nil, dismissalPolicy: .immediate) }
        return true
    }

    #if DEBUG
    /// `HERMES_LIVE=needs` shows an activity waiting on an approval, and `steps` one a few steps in.
    static func debugShow() {
        guard let kind = ProcessInfo.processInfo.environment["HERMES_LIVE"],
              let bot = AppStore.shared.sortedBots.first(where: { $0.usesBotChat }) else { return }
        let state: BotActivityAttributes.ContentState = kind == "needs"
            ? .init(phase: .needs, status: "Needs your OK", detail: "Run the export script in ~/reports", prompt: "debug", generation: 0)
            : kind == "apps"
            ? .init(phase: .working, status: "Checking Notion", icon: "doc.richtext", app: "notion.com",
                    trail: ["magnifyingglass", "app:linear.app", "app:nowhere.example"])
            : .init(phase: .working, status: "Checking your inbox", icon: "envelope", trail: ["magnifyingglass", "safari", "doc.on.doc"])
        let attributes = BotActivityAttributes(profile: bot.profile, session: "debug", botName: bot.name, colorHex: "", started: .now)
        Task {
            // Long enough for the icons to arrive, since the activity draws once.
            if kind == "apps" { try? await Task.sleep(for: .seconds(6)) }
            await close(session: "debug", state: nil, dismissal: .immediate)
            _ = try? Activity.request(attributes: attributes, content: .init(state: state, staleDate: nil), pushType: nil)
        }
    }
    #endif

    /// Draws each again, as when the lock is turned on or off and its words go or come back.
    static func redraw() {
        Task { await redrawAll() }
    }

    private nonisolated static func redrawAll() async {
        for activity in Activity<BotActivityAttributes>.activities { await activity.update(activity.content) }
    }

    private static func follow(id: String, profile: String, session: String,
                               tokens: Activity<BotActivityAttributes>.PushTokenUpdates) {
        guard followed.insert(id).inserted else { return }
        Task {
            for await token in tokens {
                let text = token.map { String(format: "%02x", $0) }.joined()
                try? await AppStore.shared.api(for: profile)?.registerLiveActivity(session: session, token: text, started: true)
            }
        }
    }

    /// Allow or Deny from the Lock Screen, the island or the widget. Only once the Mac has taken it does the
    /// activity go back to working, and the Mac's next push says what the bot is really doing. Otherwise the
    /// buttons stay and it says why, or, for an approval that's no longer waiting, says that and drops them.
    private static func answer(_ intent: AnswerApprovalIntent) async {
        let prompt = intent.prompt, session = intent.session
        var outcome = ApprovalAnswer.failed(.notSent)
        if let api = AppStore.shared.api(for: intent.profile) {
            outcome = await .send(allow: intent.allow, session: session, prompt: prompt, generation: intent.generation, api: api)
        }
        let problem = outcome.problem
        switch outcome {
        case .answered:
            await settle(session: session, prompt: prompt, saying: "Thinking", working: true)
        case .expired(let running):
            await settle(session: session, prompt: prompt, saying: problem ?? "", working: running)
        case .failed:
            await note(problem, session: session, prompt: prompt)
        case .choose:
            await note(problem, session: session, prompt: prompt, answerable: false)
        }
        // The Mac's own word first, since a fresh copy of the inbox would write over the note.
        await AppStore.shared.refreshInbox()
        guard let saved = InboxSnapshot.load() else { return }
        let changed = if case .failed = outcome, let problem { saved.noting(problem, prompt: prompt, at: .now) } else { saved.settling(prompt: prompt) }
        if changed.save() { WidgetCenter.shared.reloadTimelines(ofKind: "Inbox") }
    }

    /// The approval is dealt with: back to working, or ended when its turn is over.
    private nonisolated static func settle(session: String, prompt: String, saying status: String, working: Bool) async {
        for activity in Activity<BotActivityAttributes>.activities
        where activity.attributes.session == session && activity.content.state.prompt == prompt {
            let state = BotActivityAttributes.ContentState(phase: working ? .working : .done, status: status,
                                                           icon: working ? ActivityIcon.thinking : nil,
                                                           trail: activity.content.state.trail)
            if working {
                await activity.update(.init(state: state, staleDate: nil))
            } else {
                await activity.end(.init(state: state, staleDate: nil), dismissalPolicy: .after(.now.addingTimeInterval(120)))
            }
        }
    }

    /// Says why the answer didn't go through, with the approval and its buttons as they were, or without the
    /// buttons when only the chat can answer it.
    private nonisolated static func note(_ problem: String?, session: String, prompt: String, answerable: Bool = true) async {
        for activity in Activity<BotActivityAttributes>.activities
        where activity.attributes.session == session && activity.content.state.prompt == prompt {
            var state = activity.content.state
            state.problem = problem
            if !answerable { state.prompt = nil }
            await activity.update(.init(state: state, staleDate: nil))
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

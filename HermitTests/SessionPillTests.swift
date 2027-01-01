import Foundation
import Testing
@testable import Hermit

struct SessionPillTests {
    private func session(_ id: String, source: String = "api_server", title: String? = nil, preview: String? = nil,
                         count: Int = 4, active: Double) -> SessionInfo {
        SessionInfo(id: id, source: source, title: title, preview: preview, messageCount: count, lastActive: active,
                    startedAt: nil, inputTokens: nil, outputTokens: nil, estimatedCostUsd: nil)
    }

    private let bot = Bot(profile: "family", name: "Family", shape: .triangle, color: .green, sessionId: "chat")

    /// Hiding the row did nothing on another session, because it was always shown there.
    @Test func theSwitchDecidesAndOnlyAnUnsetOneFollowsTheSession() {
        var away = bot
        away.pickedSession = true
        #expect(!SessionPills.shows(away, choice: false))
        #expect(SessionPills.shows(away, choice: true) && SessionPills.shows(bot, choice: true))
        #expect(SessionPills.shows(away, choice: nil))
        #expect(!SessionPills.shows(bot, choice: nil) && !SessionPills.shows(bot, choice: false))
    }

    @Test func routinesTheBotChatArchivedAndEmptySessionsGetNoPill() {
        let all = [
            session("chat", title: "Bot Chat", active: 9),
            session("run", source: "cron", title: "family-morning-briefing", active: 8),
            session("old", title: "Trip", active: 7),
            session("gone", title: "Archived", active: 6),
            session("empty", count: 0, active: 5),
            session("tg", source: "telegram", title: "Add image event", active: 4),
        ]
        let pills = SessionPills.pick(all, bot: bot, botChat: "chat", archived: ["gone"])
        #expect(pills.map(\.id) == ["old", "tg"])
    }

    @Test func theOpenSessionKeepsItsPillEvenPastTheLimit() {
        var picked = bot
        picked.sessionId = "oldest"
        picked.pickedSession = true
        let all = (0..<10).map { session("s\($0)", active: Double(100 - $0)) } + [session("oldest", active: 1)]
        let pills = SessionPills.pick(all, bot: picked, botChat: "chat", archived: [])
        #expect(pills.count == SessionPills.shown)
        #expect(pills.last?.id == "oldest")
    }

    @Test func aTitleThatIsOnlyTheBotsNameFallsBackToTheFirstMessage() {
        #expect(SessionPills.label(session("a", title: "Family", preview: "Pack lunches", active: 1), bot: bot) == "Pack lunches")
        #expect(SessionPills.label(session("b", title: "Trip plan", active: 1), bot: bot) == "Trip plan")
        #expect(SessionPills.label(session("c", active: 1), bot: bot) == "Untitled")
    }

    @Test func aNewSessionIsNamedAfterItsFirstLine() {
        #expect(ChatModel.sessionTitle(for: "Testing a new session") == "Testing a new session")
        #expect(ChatModel.sessionTitle(for: "Plan the trip\nwith details") == "Plan the trip")
        #expect(ChatModel.sessionTitle(for: "Can you look over the Big Sur itinerary and add drive times, please?")
                == "Can you look over the Big Sur itinerary…")
        #expect(ChatModel.sessionTitle(for: "  ") == "New chat")
    }

    @Test func aLongLabelIsCutForItsPill() {
        #expect(SessionPills.short("Short one") == "Short one")
        #expect(SessionPills.short("Starting a second session today") == "Starting a second s…")
    }
}

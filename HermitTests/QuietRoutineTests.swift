import Foundation
import Testing
@testable import Hermit

/// The bridge decides which routines notify in the same way, in `keeps_running`.
struct QuietRoutineTests {
    private func job(_ rest: String) throws -> Job {
        try JSONDecoder().decode(Job.self, from: Data(#"{"id": "a", "name": "Sweep", \#(rest)}"#.utf8))
    }

    @Test func onlyARoutineWithNoEndKeepsRunning() throws {
        #expect(try job(#""schedule": {"kind": "interval", "minutes": 30}, "repeat": {"times": null, "completed": 4}"#).keepsRunning)
        #expect(try job(#""schedule": {"kind": "cron", "expr": "0 8 * * *"}"#).keepsRunning)
        #expect(try !job(#""schedule": {"kind": "interval", "minutes": 360}, "repeat": {"times": 20, "completed": 1}"#).keepsRunning)
        #expect(try !job(#""schedule": {"kind": "once"}, "repeat": {"times": 1, "completed": 0}"#).keepsRunning)
    }

    @Test func whereItsResultGoesIsRead() throws {
        #expect(try job(#""deliver": "bot-chat""#).deliver == "bot-chat")
    }

    @Test func aRepeatThisAppDoesntKnowStillLoads() throws {
        #expect(try job(#""repeat": "forever""#).keepsRunning)
        #expect(try job(#""repeat": {"times": "many"}"#).keepsRunning)
    }
}

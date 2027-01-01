import Foundation
import Testing
@testable import Hermit

@Suite struct HermesHealthTests {
    private func health(_ bots: String, signIns: String = "", checked: Int = 100) throws -> HermesHealth {
        try JSONDecoder().decode(HermesHealth.self, from: Data(#"{"checked": \#(checked), "bots": [\#(bots)], "signIns": [\#(signIns)]}"#.utf8))
    }

    private let checked = Date(timeIntervalSince1970: 100)
    private var at: String { "at \(checked.formatted(date: .omitted, time: .shortened))" }

    private func bot(_ profile: String, _ answers: String? = "yes", fix: String? = nil, itself: Bool? = false, all: Bool? = false) -> String {
        func word(_ value: String?) -> String { value.map { "\"\($0)\"" } ?? "null" }
        func flag(_ value: Bool?) -> String { value.map(String.init) ?? "null" }
        return #"{"profile": "\#(profile)", "name": null, "answers": \#(word(answers)), "fix": \#(word(fix)), "pausedItself": \#(flag(itself)), "pausedWithAll": \#(flag(all)), "resume": \#(itself == true ? "\"hermes -p \(profile) resume\"" : "null")}"#
    }

    private func steps(_ health: HermesHealth, problem: String? = nil, host: String = "Mac") -> [HermesHealth.Step] {
        health.steps(compatibility: problem, host: host) { $0.profile.capitalized }
    }

    @Test func allWellIsOneQuietLine() throws {
        let well = try health([bot("default"), bot("sales")].joined(separator: ","))
        #expect(steps(well).isEmpty)
        #expect(well.running == "Running")
        #expect(well.unknownSignIns == nil)
        #expect(well.summary(steps: 0, compatible: true, now: checked) == "Nothing needs attention. Checked \(at).")
    }

    @Test func whatIsntKnownIsNeverCalledFine() throws {
        let unsure = "No problems found, but some of this isn't known. Checked \(at)."
        let well = try health(bot("default"))
        #expect(well.summary(steps: 0, compatible: nil, now: checked) == unsure)
        for one in [bot("sales", nil), bot("sales", "a word from a newer bridge"), bot("sales", itself: nil), bot("sales", all: nil)] {
            let found = try health(one)
            #expect(found.summary(steps: 0, compatible: true, now: checked) == unsure)
            #expect(steps(found).isEmpty)
        }
        #expect(try health(bot("sales", nil)).bots[0].state == "Not known")
        #expect(try health(bot("sales", nil)).running == "Not known")
        #expect(try health("").summary(steps: 0, compatible: true, now: checked) == unsure)
        let key = try health(bot("sales"), signIns: #"{"provider": "OpenRouter", "needed": false, "ended": false, "command": null, "bots": ["sales"]}, {"provider": null, "needed": false, "bots": ["sales"]}"#)
        // A key Hermes doesn't track is explained below the summary, not counted against the check.
        #expect(key.summary(steps: 0, compatible: true, now: checked) == "No problems found. Checked \(at).")
        #expect(key.summary(steps: 0, compatible: nil, now: checked) == unsure)
        #expect(key.unknownSignIns == "Hermes doesn't say whether your sign-in or key for OpenRouter or another provider still works. If a bot can't answer, its chat usually says why.")
    }

    @Test func aPausedBotIsNeverCalledStopped() throws {
        let found = try health([bot("default"), bot("sales", itself: true)].joined(separator: ","))
        #expect(found.bots.map(\.state) == ["Answering", "Paused"])
        #expect(found.bots[1].note == "Chats in Hermit still work")
        let step = try #require(steps(found).first)
        #expect(step.title == "Sales is paused")
        #expect(step.detail == "Its routines aren't starting. Messages to it from other apps, such as Telegram, mostly get a note that it's paused. Chats in Hermit still work, and work already going carries on. To lift the pause, open Terminal on your Mac and run this.")
        #expect(step.command == "hermes -p sales resume")
        #expect(!step.detail.contains("task board"))  // one bot's pause doesn't hold it
        #expect(!step.detail.lowercased().contains("stopped"))
    }

    @Test func aPauseOnEveryBotIsToldOnceAndApartFromOneBots() throws {
        let found = try health([bot("default", all: true), bot("sales", itself: true, all: true), bot("family", all: true)].joined(separator: ","))
        let told = steps(found)
        #expect(told.map(\.title) == ["Every bot is paused", "Sales is paused by itself too"])
        #expect(told.map(\.command) == ["hermes -p default resume", "hermes -p sales resume"])
        #expect(told[0].detail.contains("Routines and the task board (Kanban)"))
        #expect(told[1].detail.hasSuffix("It lifts the pause on every bot too."))
    }

    @Test func botsWithOneCauseShareOneStep() throws {
        let start = "hermes -p default gateway start"
        let down = try health((["default"] + (1...5).map { "bot\($0)" }).map { bot($0, "no", fix: start) }.joined(separator: ",")
                              + "," + bot("sales", "no", fix: "hermes -p sales gateway start"))
        #expect(down.running == "Not running")
        #expect(steps(down).map(\.title) == ["Default, Bot1, Bot2 and 3 others aren't running", "Sales isn't running"])
        #expect(steps(down).map(\.command) == [start, "hermes -p sales gateway start"])
        #expect(steps(down)[1].detail == "Hermes is off for this bot, so chats and routines don't work. To start it, open Terminal on your Mac and run this.")
        #expect(steps(down, host: "server")[1].detail.hasSuffix("To start it, run this on your server."))

        let stuck = try health(bot("default", "stuck", fix: "hermes -p default gateway restart"))
        #expect(stuck.running == "Not answering")
        #expect(steps(stuck)[0].detail == "Hermes took too long to answer for this bot. It may be busy, so check again in a minute. If it stays like this, restarting Hermes may help, though it can interrupt a bot that's working. To restart it, open Terminal on your Mac and run this.")
        #expect(!steps(stuck)[0].detail.contains("asks"))
        let unserved = try health([bot("default"), bot("sales", "unserved", fix: "hermes gateway list")].joined(separator: ","))
        #expect(unserved.running == "Running")
        #expect(steps(unserved)[0].title == "Hermes isn't answering for Sales")
    }

    @Test func withNoCommandThatWouldHelpNoneIsPromised() throws {
        let off = steps(try health(bot("default", "no")), host: "server")[0]
        #expect(off.command == nil)
        #expect(off.detail == "Hermes is off for this bot, so chats and routines don't work. Start Hermes on your server the way it was first set up.")
        let slow = steps(try health([bot("default", "stuck"), bot("sales")].joined(separator: ",")))[0]
        #expect(slow.command == nil)
        #expect(slow.detail == "Hermes took too long to answer for this bot. It may be busy, so check again in a minute.")
    }

    @Test func aCheckThatFailedSaysWhenTheLastOneWas() {
        let time = checked.formatted(date: .omitted, time: .shortened)
        #expect(HermesHealth.notChecked(since: nil) == "Hermes couldn't be checked just now.")
        #expect(HermesHealth.notChecked(since: checked, now: checked) == "Hermes couldn't be checked just now. Last checked at \(time).")
        let later = HermesHealth.notChecked(since: checked, now: checked.addingTimeInterval(86_400))
        #expect(later.hasPrefix("Hermes couldn't be checked just now. Last checked on \(checked.formatted(.dateTime.weekday(.wide)))"))
        #expect(later.hasSuffix(" at \(time)."))
    }

    @Test func aPauseOnABotThatIsntRunningDoesntPromiseChats() throws {
        let found = try health(bot("sales", "no", itself: true))
        #expect(found.bots[0].state == "Not running")
        #expect(found.bots[0].note == nil)
        #expect(!steps(found).contains { $0.detail.contains("Chats in Hermit still work") })
    }

    @Test func aSignInSaysWhoItHoldsUpAndWhatToRun() throws {
        let codex = #"{"provider": "OpenAI Codex", "needed": true, "ended": false, "command": "hermes -p default auth add openai-codex --type oauth", "bots": ["default", "sales"]}"#
        let qwen = #"{"provider": "Qwen", "needed": true, "ended": true, "command": "hermes -p sales model", "bots": []}"#
        let told = steps(try health([bot("default"), bot("sales")].joined(separator: ","), signIns: codex + "," + qwen), problem: "Update Hermes.")
        #expect(told.map(\.title) == ["Hermes and Hermit don't match", "Sign in to OpenAI Codex again", "Qwen needs replacing"])
        #expect(told[1].detail == "Default and Sales can't use OpenAI Codex until you do. To sign in, open Terminal on your Mac and run this.")
        #expect(told[2].detail == "Qwen no longer offers this sign-in, so anything that uses it has to change. To choose another model, open Terminal on your Mac and run this.")
    }

    @Test func answersForOneBotAtATimeArePutTogether() throws {
        let shared = { (who: String) in #"{"provider": "Nous Portal", "needed": true, "command": "hermes -p default portal", "bots": ["\#(who)"]}"# }
        let all = try #require(HermesHealth.merged([try health(bot("default"), signIns: shared("default"), checked: 200),
                                                    try health(bot("sales"), signIns: shared("sales"), checked: 100)]))
        #expect(all.bots.map(\.profile) == ["default", "sales"])
        #expect(all.signIns.map(\.bots) == [["default", "sales"]])
        #expect(all.checked == 100)
        #expect(HermesHealth.merged([]) == nil)
    }

    @Test @MainActor func lookingAgainReplacesTooOld() async throws {
        let mac = try await FakeMac(keys: ["hd_one"], profiles: ["default"])
        defer { mac.stop() }
        mac.give("/app/status", ["push": true])
        let api = HermesAPI(baseURL: URL(string: mac.address)!, profile: "default", key: "hd_one")
        let check = HermesCheck()
        await check.look([api])
        #expect(check.note == HermesHealth.tooOld)
        #expect(check.canCheckAgain)
        // The plugin is updated while the page is open.
        mac.give("/app/hermes-health", ["checked": 1, "bots": [["profile": "sales", "answers": "yes"]], "signIns": [[String: Any]]()])
        mac.hold("/hermes-health")
        let again = Task { await check.look([api]) }
        for _ in 0..<100 where mac.heldCount == 0 { try await Task.sleep(for: .milliseconds(20)) }
        #expect(check.loading && check.note == nil && !check.canCheckAgain)
        mac.letGo()
        await again.value
        #expect(check.note == nil && !check.canCheckAgain && !check.loading)
        #expect(check.health?.bots.map(\.profile) == ["sales"])
        mac.set(reachable: false)
        await check.look([api])
        #expect(check.health == nil && check.canCheckAgain)
        #expect(check.note?.contains("Last checked") == true)
    }

    @Test @MainActor func aSlowLookNeverReplacesANewerOne() async throws {
        let mac = try await FakeMac(keys: ["hd_one"], profiles: ["default"])
        defer { mac.stop() }
        mac.give("/app/status", ["push": true])
        let api = HermesAPI(baseURL: URL(string: mac.address)!, profile: "default", key: "hd_one")
        let check = HermesCheck()
        mac.hold("/hermes-health")  // its answer is made when it's let go, so this one is asked with a key that fails
        let slow = Task { await check.look([HermesAPI(baseURL: URL(string: mac.address)!, profile: "default", key: "hd_wrong")]) }
        for _ in 0..<100 where mac.heldCount == 0 { try await Task.sleep(for: .milliseconds(20)) }
        mac.give("/app/hermes-health", ["checked": 1, "bots": [["profile": "sales"]], "signIns": [[String: Any]]()])
        let quick = Task { await check.look([api]) }
        for _ in 0..<100 where mac.heldCount < 2 { try await Task.sleep(for: .milliseconds(20)) }
        mac.letGo(1)
        await quick.value
        #expect(check.health != nil)
        mac.letGo(0)
        await slow.value
        #expect(check.health != nil && check.note == nil)
    }

    @Test func onlyTheBridgesOwn404MeansTooOld() async throws {
        let mac = try await FakeMac(keys: ["hd_one"], profiles: ["default"])
        defer { mac.stop() }
        let api = HermesAPI(baseURL: URL(string: mac.address)!, profile: "default", key: "hd_one")
        mac.give("/app/status", ["push": true])
        // Hermes's own listener, a bot it doesn't serve, and a proxy with nothing behind it.
        for odd in [[:], ["error": ["message": "Unknown profile", "code": "profile_not_served"]], ["detail": "Not Found"]] as [[String: Any]] {
            mac.answerOddly("/app/hermes-health", 404, odd)
            await #expect(throws: APIError.self) { _ = try await HermesHealth.ask([api]) }
        }
        for status in [502, 503] {
            mac.answerOddly("/app/hermes-health", status)
            await #expect(throws: APIError.self) { _ = try await HermesHealth.ask([api]) }
        }
        // Hermes's dashboard uses the bridge's words, but it isn't the bridge.
        mac.answerOddly("/app/hermes-health", 404, ["error": "not found"])
        mac.answerOddly("/app/status", 404, ["error": "not found"])
        await #expect(throws: APIError.self) { _ = try await HermesHealth.ask([api]) }
        mac.answerOddly("/app/status", nil)
        #expect(try await HermesHealth.ask([api]) == nil)
    }

    @Test func anOlderBridgeIsToldApartFromOneThatCantAnswer() async throws {
        let mac = try await FakeMac(keys: ["hd_one"], profiles: ["default"])
        defer { mac.stop() }
        let api = HermesAPI(baseURL: URL(string: mac.address)!, profile: "default", key: "hd_one")
        mac.give("/app/status", ["push": true])
        #expect(try await HermesHealth.ask([api]) == nil)
        #expect(HermesHealth.tooOld.contains("Hermit plugin"))
        // Fields left out, as a bridge between versions might, still read.
        mac.give("/app/hermes-health", ["checked": 1, "bots": [["profile": "sales"]], "signIns": [[String: Any]]()])
        #expect(try await HermesHealth.ask([api])?.bots.first?.state == "Not known")
        mac.set(reachable: false)
        await #expect(throws: APIError.self) { _ = try await HermesHealth.ask([api]) }
    }

    @Test func oneBotsRefusedKeyLeavesOnlyThatBotNotKnown() async throws {
        let mac = try await FakeMac(keys: ["key-default"], profiles: ["default", "sales"])
        defer { mac.stop() }
        mac.give("/app/hermes-health", ["checked": 1, "bots": [["profile": "default", "answers": "yes", "pausedItself": false, "pausedWithAll": false]], "signIns": [[String: Any]]()])
        let apis = ["default", "sales"].map { HermesAPI(baseURL: URL(string: mac.address)!, profile: $0, key: "key-\($0)") }
        let found = try #require(try await HermesHealth.ask(apis))
        #expect(Dictionary(uniqueKeysWithValues: found.bots.map { ($0.profile, $0.state) }) == ["default": "Answering", "sales": "Not known"])
        await #expect(throws: APIError.self) { _ = try await HermesHealth.ask([apis[1]]) }
    }

    @MainActor @Test func theDemoShowsAPausedBotAndASignIn() async throws {
        let found = try #require(try await HermesAPI(baseURL: DemoServer.baseURL, profile: "default", key: "demo").hermesHealth())
        #expect(found.bots.filter(\.paused).map(\.profile) == ["marketing"])
        #expect(steps(found).count == 2)
    }
}

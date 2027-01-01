import Foundation
import Testing
@testable import Hermit

@Suite struct HermesManageTests {
    private let now = Date(timeIntervalSince1970: 10_000)

    private func restart(_ fields: String) throws -> HermesRestart {
        try JSONDecoder().decode(HermesRestart.self, from: Data("{\(fields)}".utf8))
    }

    private func status(_ restart: HermesRestart) -> HermesHealth.Step? {
        restart.status(now: now) { $0.name ?? $0.profile.capitalized }
    }

    @Test func aRestartSaysWhatItsDoing() throws {
        let waiting = try restart(#""can": false, "stage": "waiting", "since": 9990, "bots": [{"profile": "sales", "name": null}, {"profile": "family", "name": "Family"}], "more": true"#)
        #expect(status(waiting)?.title == "Waiting for Sales and Family")
        #expect(status(waiting)?.detail == "Hermes waits until nothing is running, then restarts.")
        #expect(waiting.waiting && waiting.going && waiting.lookAgain == .seconds(2))
        #expect(status(try restart(#""can": false, "stage": "waiting", "bots": [], "more": true"#))?.title == "Waiting for work to finish")
        #expect(status(try restart(#""can": false, "stage": "waiting""#))?.title == "Waiting for a quiet moment")
        let restarting = try restart(#""can": false, "stage": "restarting", "since": 9990"#)
        #expect(status(restarting)?.title == "Restarting Hermes")
        #expect(!restarting.waiting && restarting.going)
    }

    @Test func howItWentIsSaidForAWhile() throws {
        let back = status(try restart(#""can": true, "stage": "back", "since": 9990"#))
        #expect(back?.title == "Hermes is back" && back?.detail == "")
        #expect(status(try restart(#""can": true, "stage": "failed", "since": 9990, "why": "There was no quiet moment."# + "\""))?.detail == "There was no quiet moment.")
        #expect(status(try restart(#""can": true, "stage": "cancelled", "since": 9990"#))?.detail == "Hermes wasn't restarted.")
        for stage in ["back", "failed", "cancelled"] {
            let old = try restart(#""can": true, "stage": "\#(stage)", "since": 10"#)
            #expect(status(old) == nil)
            #expect(old.lookAgain == nil)
        }
        // One that never came back is said however long ago it was.
        let late = try restart(#""can": false, "stage": "late", "since": 10, "command": "hermes -p default gateway start""#)
        #expect(status(late)?.command == "hermes -p default gateway start")
        #expect(late.going && !late.waiting)
    }

    @Test func aHermesTooOldToRestartShowsNothing() throws {
        #expect(try !restart(#""can": false"#).hasSomething)
        #expect(try restart(#""can": false, "cannot": "Nothing would start it again.""#).hasSomething)
        let newer = try restart(#""can": false, "stage": "a word from a newer bridge", "since": 9990"#)
        #expect(status(newer) == nil && !newer.going)
    }

    @Test func theWarningSaysWhatStopsAndWhatDoesnt() throws {
        let words = try restart(#""can": true, "apart": ["sales"]"#).warning { $0.capitalized }
        #expect(words.hasPrefix("Hermes waits until nothing is running. Then your bots are away for a minute or two."))
        #expect(words.contains("left running in the background stops"))
        #expect(words.hasSuffix("Sales runs a Hermes of its own, which isn't restarted."))
        #expect(try !restart(#""can": true"#).warning { $0 }.contains("of its own"))
    }

    private func person(_ name: String?, app: String? = "telegram") -> HermesPeople.Person {
        .init(id: "a", profile: "sales", app: app, name: name, account: "501", at: nil)
    }

    @Test func approvingNamesThePersonTheBotAndTheAppAndWhoChoseTheName() {
        let asked = person("Sam Lee").approving(bot: "Sales")
        #expect(asked.title == "Let \u{2068}Sam Lee\u{2069} message Sales?")
        #expect(asked.detail.hasPrefix("They can ask Sales for anything it can do, and use all its commands from Telegram. "
            + "That includes turning off its approval requests and restarting Hermes."))
        #expect(asked.detail.contains("They chose that name themselves, so check it's who you expect: Telegram account \u{2068}501\u{2069}."))
        #expect(person(nil).approving(bot: "Sales").detail.contains("They gave no name"))
        #expect(person("Sam").removing(bot: "Sales").detail.contains("unless another Hermes setting, such as a role or a group, lets them in"))
        #expect(person(nil).removing(bot: "Sales").title == "Remove Someone with no name?")
        #expect(person("Sam").line(bot: "Sales", waiting: true) == "Wants to message Sales · Telegram account \u{2068}501\u{2069}")
        #expect(person("Sam").line(bot: "Sales", waiting: false).hasPrefix("Can message Sales"))
    }

    @Test func removingSaysWhenHermesMayStillLetThemIn() {
        #expect(HermesPeople.removed(nil, bot: "Sales") == "Removed from the people approved for Sales. Another Hermes setting, such as a role or a group, could still let them in.")
        #expect(HermesPeople.removed("list", bot: "Sales").contains("can still message Sales"))
        #expect(HermesPeople.removed("restart", bot: "Sales").contains("until it restarts"))
        #expect(HermesPeople.removed("settings", bot: "Sales").contains("Another Hermes setting still lets them in"))
        #expect(HermesPeople.appName("whatsapp") == "WhatsApp")
        #expect(HermesPeople.appName("some_app") == "Some App")
        #expect(HermesPeople.appName(nil) == "another app")
    }

    @Test func anOlderBridgeHasNeitherAndARefusalIsPassedOn() async throws {
        let mac = try await FakeMac(keys: ["hd_one"], profiles: ["default"])
        defer { mac.stop() }
        let api = HermesAPI(baseURL: URL(string: mac.address)!, profile: "default", key: "hd_one")
        mac.give("/app/status", ["push": true])
        #expect(try await api.hermesRestart() == nil)
        #expect(try await api.hermesPeople() == nil)
        mac.give("/app/hermes-people", ["known": true, "waiting": [["id": "abc", "profile": "sales"]], "allowed": [[String: Any]](), "ok": true, "still": "restart"])
        let one = try #require(try await api.hermesPeople()?.waiting.first)
        #expect(one.shownName == "Someone with no name")
        #expect(try await api.answerPerson(one, approve: false) == "restart")
        let sent = try #require(mac.sent("/hermes-people").last)
        #expect(sent as? [String: String] == ["action": "remove", "profile": "sales", "id": "abc"])
    }

    @Test func anAnswerThatDoesntSayItWorkedIsntTakenAsOne() async throws {
        let mac = try await FakeMac(keys: ["hd_one"], profiles: ["default"])
        defer { mac.stop() }
        let api = HermesAPI(baseURL: URL(string: mac.address)!, profile: "default", key: "hd_one")
        for odd in [[:], ["ok": false], ["error": "no"], ["ok": "yes"]] as [[String: Any]] {
            mac.give("/app/hermes-people", odd)
            await #expect(throws: APIError.self) { _ = try await api.answerPerson(person("Sam"), approve: true) }
        }
    }

    @Test @MainActor func aRestartThatCantBeSeenLosesItsButtonsUntilItCan() async throws {
        let mac = try await FakeMac(keys: ["hd_one"], profiles: ["default"])
        defer { mac.stop() }
        let api = HermesAPI(baseURL: URL(string: mac.address)!, profile: "default", key: "hd_one")
        let watch = HermesRestartWatch()
        mac.give("/app/hermes-restart", ["can": false, "stage": "waiting"])
        await watch.look(api)
        #expect(watch.restart?.waiting == true && !watch.lost)
        mac.set(reachable: false)
        for _ in 0..<2 {
            await watch.look(api)
            #expect(watch.restart == nil && watch.lost && watch.lookAgain == .seconds(2))
        }
        mac.set(reachable: true)
        mac.give("/app/hermes-restart", ["can": true, "stage": "back"])
        await watch.look(api)
        #expect(watch.restart?.can == true && !watch.lost && watch.returns == 1)
        await watch.look(api)
        #expect(watch.returns == 1)
        // With nothing going there's nothing to have lost sight of.
        mac.set(reachable: false)
        await watch.look(api)
        #expect(watch.restart == nil && !watch.lost)
    }

    @Test @MainActor func peopleThatCantBeSeenGoAndANoteLastsUntilTheNextLook() async throws {
        let mac = try await FakeMac(keys: ["hd_one"], profiles: ["default"])
        defer { mac.stop() }
        let api = HermesAPI(baseURL: URL(string: mac.address)!, profile: "default", key: "hd_one")
        let watch = HermesPeopleWatch()
        mac.give("/app/hermes-people", ["known": true, "waiting": [["id": "abc", "profile": "sales", "name": "Sam"]], "allowed": [[String: Any]](), "ok": true])
        await watch.look(api)
        let one = try #require(watch.people?.waiting.first)
        await watch.answer(one, approve: true, bot: "Sales", api)
        #expect(watch.note == "\u{2068}Sam\u{2069} can message Sales now." && watch.answers == 1 && watch.answering == nil)
        await watch.look(api)
        #expect(watch.note == nil && watch.people != nil)
        mac.set(reachable: false)
        await watch.look(api)
        #expect(watch.people == nil && watch.problem != nil)
    }

    @Test @MainActor func aLookFromBeforeAnAnswerDoesntBringThePersonBack() async throws {
        let mac = try await FakeMac(keys: ["hd_one"], profiles: ["default"])
        defer { mac.stop() }
        let api = HermesAPI(baseURL: URL(string: mac.address)!, profile: "default", key: "hd_one")
        let watch = HermesPeopleWatch()
        mac.hold("/hermes-people")
        let slow = Task { await watch.look(api) }
        for _ in 0..<100 where mac.heldCount == 0 { try await Task.sleep(for: .milliseconds(20)) }
        mac.give("/app/hermes-people", ["known": true, "waiting": [[String: Any]](), "allowed": [[String: Any]](), "ok": true])
        let answer = Task { await watch.answer(person("Sam"), approve: false, bot: "Sales", api) }
        for _ in 0..<2 {  // the answer, then its own look
            for _ in 0..<100 where mac.heldCount < 2 { try await Task.sleep(for: .milliseconds(20)) }
            mac.letGo(1)
        }
        await answer.value
        mac.give("/app/hermes-people", ["known": true, "waiting": [[String: Any]](), "allowed": [["id": "a", "profile": "sales"]]])
        mac.letGo(0)
        await slow.value
        #expect(watch.people?.allowed.isEmpty == true)
    }

    @Test func aListThatIsCutShortSaysSo() throws {
        func people(_ hidden: String) throws -> HermesPeople {
            try JSONDecoder().decode(HermesPeople.self, from: Data(#"{"known": true, "waiting": [], "allowed": []\#(hidden)}"#.utf8))
        }
        #expect(try people(#", "hidden": 13"#).leftOut?.hasPrefix("13 more people are allowed but not shown.") == true)
        #expect(try people(#", "hidden": 1"#).leftOut?.hasPrefix("1 more person is allowed") == true)
        #expect(try people(#", "hidden": 0"#).leftOut == nil)
        #expect(try people("").leftOut == nil)
    }

    @Test func theDemoRestartsAndApprovesOnlyInTheDemo() async throws {
        let api = HermesAPI(baseURL: DemoServer.baseURL, profile: "default", key: "demo")
        #expect(try await api.hermesRestart()?.can == true)
        #expect(try await api.restartHermes().stage == "waiting")
        #expect(try await api.restartHermes(cancel: true).can)
        let waiting = try #require(try await api.hermesPeople()?.waiting.first)
        _ = try await api.answerPerson(waiting, approve: true)
        let after = try #require(try await api.hermesPeople())
        #expect(after.waiting.isEmpty)
        #expect(after.allowed.first?.name == waiting.name)
        _ = try await api.answerPerson(after.allowed[0], approve: false)
        #expect(try await api.hermesPeople()?.allowed.contains { $0.id == waiting.id } == false)
    }
}

import Foundation
import Testing
@testable import Hermit

/// Several jobs on one approval, as Hermes sends them.
struct ProposedJobsTests {
    private func control(_ rest: String) throws -> PendingControl {
        try JSONDecoder().decode(PendingControl.self, from: Data(
            #"{"kind": "approval", "prompt_id": "p1", "execution_generation": 2, "choices": ["once", "deny"]\#(rest)}"#.utf8))
    }

    private let two = #", "jobs": [{"index": 1, "name": "Sweep", "summary": "\"Sweep\" (daily at 8:00 AM): Look (twice): then stop"}, {"index": 2, "name": "Acme deal", "summary": "\"Acme deal\" (once, Mar 3): Remind me"}]"#

    @Test func eachJobSaysWhenAndAllOfWhat() throws {
        let jobs = try control(two).jobs
        #expect(jobs.map(\.index) == [1, 2])
        #expect(jobs[0].parts == (when: "daily at 8:00 AM", detail: "Look (twice): then stop"))
        // Words in a shape this build doesn't know are shown whole.
        #expect(ProposedJob(index: 1, name: "Sweep", summary: "Sweep, daily").parts == (when: nil, detail: "Sweep, daily"))
    }

    @Test func theNoteIsWhatFollowsTheList() {
        #expect(DemoData.jobsControl.jobsNote == "Why: you said \"keep an eye on checkout for me\"")
        let changed = PendingControl(kind: "approval", promptId: "p", executionGeneration: 1, description: "Something else",
                                     choices: ["once"], jobs: DemoData.jobsControl.jobs)
        #expect(changed.jobsNote == "Something else")
    }

    @Test func onlyAnAllowOfAListNamesJobs() throws {
        let listed = try control(two)
        #expect(listed.kept(choice: "once", leavingOut: []) == [1, 2])
        #expect(listed.kept(choice: "once", leavingOut: [1]) == [2])
        #expect(listed.kept(choice: "once", leavingOut: [1, 2]) == [])
        #expect(listed.kept(choice: "deny", leavingOut: [1]) == nil)
        for plain in ["", #", "jobs": null"#, #", "jobs": []"#] {
            let control = try control(plain)
            #expect(!control.choosesJobs)
            #expect(control.kept(choice: "once", leavingOut: []) == nil)
        }
    }

    @Test func allowSaysHowManyItSchedules() throws {
        let listed = DemoData.jobsControl
        #expect(listed.allowTitle(leavingOut: []) == "Allow all 3")
        #expect(listed.allowTitle(leavingOut: [2]) == "Allow 2 of 3")
        #expect(listed.allowTitle(leavingOut: [1, 2, 3]) == "Allow")
        #expect(try control("").allowTitle(leavingOut: []) == "Allow")
    }

    @Test(arguments: [#""soon""#, #"[{"index": "1", "name": "a", "summary": "b"}]"#, #"[{"index": 1, "name": "a"}]"#,
                      #"[{"index": 1, "name": "a", "summary": "b"}, {"index": 1, "name": "c", "summary": "d"}]"#])
    func aListThatCantBeReadIsNeverAllowed(jobs: String) throws {
        let control = try control(#", "jobs": \#(jobs)"#)
        #expect(control.jobsUnreadable && control.choosesJobs)
        #expect(control.kept(choice: "once", leavingOut: []) == [])
    }
}

/// Where a routine's results go, in words.
struct RoutineDeliveryTests {
    private func words(_ deliver: String?) -> String {
        RoutineDelivery(deliver).words(profile: "sales") { $0.capitalized }
    }

    @Test func placesAreNamedWithoutTheirAddresses() {
        #expect(words("bot-chat") == "Sales's chat")
        #expect(words("bot-chat:family") == "Family's chat")
        #expect(words("telegram:-100123:7") == "Telegram")
        #expect(words("bot-chat, telegram") == "Sales's chat and Telegram")
        #expect(words("origin") == "The chat it was set up in")
        #expect(words("telegram:1,telegram:2") == "Telegram")
    }

    @Test func nothingOrLocalIsKeptInsideHermes() {
        for deliver in [nil, "", "local", "LOCAL"] as [String?] {
            #expect(RoutineDelivery(deliver).isKept)
            #expect(words(deliver) == "Kept inside Hermes")
        }
        #expect(!RoutineDelivery("local,telegram").isKept)
    }

    @Test func theBotsOwnChatIsTold() {
        #expect(RoutineDelivery("telegram,bot-chat").reachesChat(of: "sales"))
        #expect(RoutineDelivery("bot-chat:sales").reachesChat(of: "sales"))
        #expect(!RoutineDelivery("bot-chat:family").reachesChat(of: "sales"))
    }

    @Test func aNewRoutineGoesToTheChatAndAnOldOneStaysPut() throws {
        func draft(_ deliver: String) throws -> RoutineDraft {
            RoutineDraft(profile: "sales", job: try JSONDecoder().decode(Job.self, from: Data(#"{"id": "a", "name": "Sweep"\#(deliver)}"#.utf8)))
        }
        #expect(RoutineDraft(profile: "sales").deliver == "bot-chat")
        #expect(try draft(#", "deliver": "local""#).deliver == nil)
        #expect(try draft("").delivery.isKept)
        var moved = try draft(#", "deliver": "local""#)
        moved.movesToChat = true
        #expect(moved.deliver == "bot-chat")
        #expect(moved.chosenDelivery.reachesChat(of: "sales"))
        // Only one kept inside Hermes can be moved from here.
        var elsewhere = try draft(#", "deliver": "telegram""#)
        elsewhere.movesToChat = true
        #expect(elsewhere.deliver == nil)
    }

    @Test func aListOfPlacesDoesntLoseTheRoutines() throws {
        let list = try JSONDecoder().decode(JobList.self, from: Data(#"{"jobs": [{"id": "a", "deliver": ["telegram", "bot-chat"]}, {"id": "b"}, {"id": "c", "deliver": null}]}"#.utf8))
        #expect(list.jobs.map(\.deliver) == ["telegram,bot-chat", nil, nil])
    }
}

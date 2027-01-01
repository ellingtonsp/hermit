import Foundation
import Testing
@testable import Hermit

/// What Settings decides about permissions, routines and where a tip leads.
@Suite(.serialized)
struct SettingsTests {
    private func device(_ held: String) throws -> DeviceKeys.Device {
        try JSONDecoder().decode(DeviceKeys.Device.self, from: Data(#"{"id": "a", "this": false\#(held)}"#.utf8))
    }

    private func job(_ deliver: String?, name: String = "Report") throws -> Job {
        let field = deliver.map { #", "deliver": "\#($0)""# } ?? ""
        return try JSONDecoder().decode(Job.self, from: Data(#"{"id": "\#(name)", "name": "\#(name)"\#(field)}"#.utf8))
    }

    private func scheduled(_ id: String, _ cron: String, _ deliver: String) throws -> Job {
        try JSONDecoder().decode(Job.self, from: Data(#"{"id": "\#(id)", "name": "Report", "deliver": "\#(deliver)", "schedule": {"kind": "cron", "expr": "\#(cron)"}}"#.utf8))
    }

    @MainActor private func callMove(_ jobs: [Job], muted: Bool = false) -> CallMove? {
        CallMove(name: "Report", profile: "ops", jobs: jobs, isMuted: muted) { $0.capitalized }
    }

    private func catalog(_ name: String, _ about: String) throws -> CatalogConnector {
        try JSONDecoder().decode(CatalogConnector.self, from: Data(#"{"name": "\#(name)", "description": "\#(about)", "installed": false, "requires": []}"#.utf8))
    }

    @Test func aTerminalADeviceHoldsShowsWhileTerminalIsOff() throws {
        #expect(try device(#", "terminal": true"#).showsTerminal(switchedOn: false))
        #expect(try !device("").showsTerminal(switchedOn: false))
        #expect(try device("").showsTerminal(switchedOn: true))
    }

    @Test func aPermissionSaysWhichStrongerOneBringsIt() throws {
        let terminal = try device(#", "terminal": true, "computer": true, "mail": true"#)
        #expect(terminal.mailIncludedIn == "Terminal")
        #expect(terminal.computerIncludedIn == "Terminal")
        let computer = try device(#", "computer": true, "mail": true"#)
        #expect(computer.mailIncludedIn == "Computer")
        #expect(computer.computerIncludedIn == nil)
        #expect(try device(#", "mail": true"#).mailIncludedIn == nil)
    }

    @Test @MainActor func aRoutineAlreadyInItsBotsChatMovesNowhere() throws {
        for deliver in ["bot-chat", "bot-chat:ops", "telegram:123, bot-chat"] { #expect(try callMove([job(deliver)]) == nil) }
    }

    /// The call switch is kept by name, so the question covers every routine with it, and no others.
    @Test @MainActor func aCallMoveNamesEveryRoutineItChanges() throws {
        let jobs = [try scheduled("a", "0 7 * * 1-5", "telegram:123"), try scheduled("b", "0 18 * * 0", "bot-chat:family"),
                    try scheduled("c", "0 9 * * *", "bot-chat"), try job("slack", name: "Other")]
        let move = try #require(callMove(jobs))
        #expect(move.jobs.map(\.id) == ["a", "b"])
        for job in move.jobs { #expect(job.scheduleWords.map(move.question.contains) == true) }
        #expect(move.question.contains("Telegram") && move.question.contains("Family's chat"))
        #expect(!move.question.contains("Slack") && !move.question.contains("123") && !move.question.contains("Notify me"))
    }

    @Test @MainActor func aCallMoveSaysTheRoutineIsMutedHere() throws {
        #expect(try #require(callMove([job(nil)], muted: true)).question.contains("Notify me is off"))
    }

    @Test @MainActor func aCallMoveThatHalfFailsSaysWhichMoved() async throws {
        let weekdays = try scheduled("a", "0 7 * * 1-5", "telegram"), sundays = try scheduled("b", "0 18 * * 0", "slack")
        let move = try #require(callMove([weekdays, sundays]))
        let tried = Tried()
        let said = try #require(await move.run { job in
            await tried.add(job.id)
            if job.id == "a" { throw APIError(status: 500, message: "Hermes is busy.") }
        })
        #expect(await tried.ids == ["a", "b"], "One that fails doesn't stop the next")
        let moved = try #require(said.range(of: "Moved to Ops's chat: \(sundays.scheduleWords ?? "")"))
        let left = try #require(said.range(of: "Didn't move: \(weekdays.scheduleWords ?? "") (Telegram)"))
        #expect(moved.lowerBound < left.lowerBound && said.contains("Call me is still off"))
        #expect(await move.run { _ in } == nil)
    }

    @Test @MainActor func routinesThatStillRingLeaveOutMutedOnes() throws {
        let defaults = UserDefaults.standard
        let keys = ["ringingRoutines", "mutedRoutines", "mutedProfiles", "botsCanCall"]
        let saved = keys.map { defaults.object(forKey: $0) }
        defer { for (key, value) in zip(keys, saved) { defaults.set(value, forKey: key) } }
        defaults.set(["ops/Report", "ops/Check", "family/Dinner", "ops/Gone"], forKey: "ringingRoutines")
        defaults.set(["ops/Check"], forKey: "mutedRoutines")
        defaults.set(["family"], forKey: "mutedProfiles")
        defaults.set(false, forKey: "botsCanCall")
        let jobs = ["ops": [try job("bot-chat"), try job("bot-chat", name: "Check")], "family": [try job("bot-chat", name: "Dinner")]]
        #expect(AppStore().routinesThatRing(jobs) == 1)
    }

    /// Hermes changes only the fields it's sent, so moving a routine must not send back an old copy of the rest.
    @Test func movingARoutineChangesOnlyWhereItPosts() async throws {
        let api = HermesAPI(baseURL: DemoServer.baseURL, profile: "devops", key: "demo")
        let before = try #require(try await api.jobs().first { $0.deliver == "telegram" })
        try await api.updateJob(before.id, deliver: RoutineDelivery.chat)
        let after = try #require(try await api.jobs().first { $0.id == before.id })
        #expect(after.deliver == "bot-chat")
        #expect(after.prompt == before.prompt && after.name == before.name && after.scheduleText == before.scheduleText)
        try await api.updateJob(before.id, deliver: "telegram")
    }

    @Test @MainActor func tipsOpenTheSettingTheyAreAbout() {
        let defaults = UserDefaults.standard
        let keys = [Integrations.calendar, Integrations.liveActivities]
        let saved = keys.map { defaults.object(forKey: $0) }
        defer { for (key, value) in zip(keys, saved) { defaults.set(value, forKey: key) } }
        keys.forEach { defaults.set(false, forKey: $0) }
        let tips = Dictionary(uniqueKeysWithValues: Tips.candidates(store: AppStore()).map { ($0.id, $0.destination) })
        #expect(tips["calendar"] == .settings(.integrations))
        #expect(tips["live"] == .settings(.liveActivities))
        #expect(tips["device.key"].map { $0 == .settings(.devices) } ?? true)
    }

    @Test func aServerIsNotOfferedWhatOnlyAMacHas() {
        let defaults = UserDefaults.standard, saved = defaults.object(forKey: "hostPlatform")
        defer { defaults.set(saved, forKey: "hostPlatform") }
        Host.noted("linux")
        #expect(!Integrations.offersScreen)
        #expect(!Integrations.offersAndroid(hasDeviceKey: true, isOn: true))
        Host.noted("mac")
        #expect(Integrations.offersScreen)
        #expect(Integrations.offersAndroid(hasDeviceKey: true, isOn: false))
        #expect(!Integrations.offersAndroid(hasDeviceKey: false, isOn: false))
        #expect(Integrations.offersAndroid(hasDeviceKey: false, isOn: true), "A device on a shared key can still switch it off")
    }

    @Test func theSummaryModelCanBeSetAndCleared() {
        let chosen = Tidings.modelFields(ConfiguredModel(provider: "northwind", model: "fast"))["model"] as? [String: String]
        #expect(chosen == ["model": "fast", "provider": "northwind"])
        #expect(Tidings.modelFields(nil)["model"] is NSNull)
    }

    /// Against the demo's copy of what a computer answers: Focus and Messages have no reader.
    @Test func onlyWhatSomethingReadsIsOfferedInWatching() async throws {
        let watching = try await HermesAPI(baseURL: DemoServer.baseURL, profile: "devops", key: "demo").watching()
        #expect(Set(watching.sources.filter { !$0.isRead }.map(\.id)) == ["focus", "messages"])
    }

    @Test func watchingSaysProjectsReadMailOnce() throws {
        func mail(_ uses: String) throws -> Watching.Source {
            try JSONDecoder().decode(Watching.Source.self, from: Data(#"{"id": "mail", "title": "Mail", "detail": "d", "where": "mac", "uses": \#(uses), "on": true}"#.utf8))
        }
        #expect(try mail(#"["Meeting prep"]"#).readBy == ["Meeting prep", "Projects"])
        #expect(try mail(#"["Meeting prep", "Projects"]"#).readBy == ["Meeting prep", "Projects"])
    }

    @Test func connectionSaysWhatThisDeviceAllows() {
        #expect(ConnectionView.notificationState(.denied, registered: true) == "Turned off")
        #expect(ConnectionView.notificationState(.notDetermined, registered: false) == "Not allowed yet")
        #expect(ConnectionView.notificationState(.authorized, registered: false) == "Not registered yet")
        #expect(ConnectionView.notificationState(.authorized, registered: true) == "Allowed")
    }

    // MARK: Switches the computer keeps

    /// Answers each save with the whole list, as the computer does, when told to.
    @MainActor private final class Computer {
        var kept: [String] = []
        var sent: [[String]] = []
        var refuses: Set<Int> = []
        func save(_ list: [String]) async throws -> [String] {
            sent.append(list)
            let number = sent.count
            try await Task.sleep(for: .milliseconds(20))
            if refuses.contains(number) { throw APIError(status: 500, message: "It didn't save.") }
            kept = list
            return list
        }
    }

    @MainActor private func settle(_ choices: SavedChoices<[String]>) async throws {
        for _ in 0..<200 where choices.isSaving { try await Task.sleep(for: .milliseconds(10)) }
        #expect(!choices.isSaving)
    }

    @Test @MainActor func twoQuickChangesBothHold() async throws {
        let computer = Computer(), choices = SavedChoices<[String]>()
        try await choices.read { [] }
        choices.change({ $0.append("ops") }, save: computer.save)
        choices.change({ $0.append("family") }, save: computer.save)
        #expect(choices.shown == ["ops", "family"], "Both show at once")
        try await settle(choices)
        #expect(computer.sent == [["ops"], ["ops", "family"]])
        #expect(computer.kept == ["ops", "family"] && choices.shown == computer.kept)
    }

    @Test @MainActor func aFailedSavePutsBackOnlyItsOwnSwitch() async throws {
        let computer = Computer(), choices = SavedChoices<[String]>()
        computer.refuses = [1]
        try await choices.read { [] }
        choices.change({ $0.append("ops") }, save: computer.save)
        choices.change({ $0.append("family") }, save: computer.save)
        try await settle(choices)
        #expect(computer.kept == ["family"] && choices.shown == ["family"])
        #expect(choices.problem == "It didn't save.")
    }

    @Test @MainActor func anAnswerReadBeforeAChangeDoesntUndoIt() async throws {
        let computer = Computer(), choices = SavedChoices<[String]>()
        try await choices.read { [] }
        try await choices.read {
            choices.change({ $0.append("ops") }, save: computer.save)
            try await settle(choices)
            return []
        }
        #expect(choices.shown == ["ops"])
    }

    @Test func turningTheInboxSummaryOnKeepsTheBotsShown() throws {
        var overview = try JSONDecoder().decode(InboxOverview.self, from: Data(#"{"on": false, "bots": ["ops"], "waiting": true, "running": false, "choices": []}"#.utf8))
        #expect(overview.switched(on: true)["bots"] as? [String] == ["ops"])
        #expect(overview.switched(on: false)["bots"] == nil)
        overview.reads("ops", false)
        #expect(overview.switched(on: true)["bots"] as? [String] == [])
    }

    @Test @MainActor func aBotIsListedOnceAndOneElsewhereStaysToBeSwitchedOff() {
        let store = AppStore()
        let bots = [Bot(profile: "ops", name: "Plans", shape: .circle, color: .blue, sessionId: "s1", sideChat: true),
                    Bot(profile: "ops", name: "Ops Desk", shape: .circle, color: .blue), Bot(profile: "family", name: "Family", shape: .circle, color: .blue)]
        bots.forEach(store.upsert)
        defer { bots.forEach { store.remove($0, remembered: false) } }
        #expect(store.profiles(also: ["sales", "ops"]).filter { ["ops", "family", "sales"].contains($0) } == ["ops", "family", "sales"])
        #expect(store.absence(of: "ops") == nil)
        #expect(store.absence(of: "sales") != nil)
        #expect(store.displayName(handle: "ops") == "Ops Desk", "Named for its main chat, not a side chat")
    }

    @Test func aConnectorSearchFindsByNameOrPurpose() throws {
        let all = [try catalog("linear", "Issues and projects"), try catalog("notion", "Notes and docs")]
        #expect(CatalogConnector.matching("", in: all).count == 2)
        #expect(CatalogConnector.matching("issues ", in: all).map(\.name) == ["linear"])
        #expect(CatalogConnector.matching("zzz", in: all).isEmpty)
    }
}

private actor Tried {
    var ids: [String] = []
    func add(_ id: String) { ids.append(id) }
}

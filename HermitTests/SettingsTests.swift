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

    private func place(_ deliver: String?) throws -> String? {
        try job(deliver).resultsElsewhere(bot: "ops") { $0.capitalized }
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

    @Test func aRoutineAlreadyInItsBotsChatMovesNowhere() throws {
        #expect(try place("bot-chat") == nil)
        #expect(try place("bot-chat:ops") == nil)
        #expect(try place("telegram:123, bot-chat") == nil)
    }

    @Test func aRoutineThatPostsElsewhereNamesThePlace() throws {
        #expect(try place("telegram:123") == "Telegram")
        #expect(try place("bot-chat:family") == "Family's chat")
        #expect(try place(nil) == "Hermes's own records, not a chat")
        #expect(try place("local") == "Hermes's own records, not a chat")
        #expect(try place("origin") == "the chat it was set up in")
        #expect(try place("telegram, slack") == "Telegram and Slack")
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
        try await api.sendJob(before.id, to: "bot-chat")
        let after = try #require(try await api.jobs().first { $0.id == before.id })
        #expect(after.deliver == "bot-chat")
        #expect(after.prompt == before.prompt && after.name == before.name && after.scheduleText == before.scheduleText)
        try await api.sendJob(before.id, to: "telegram")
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
        #expect(!Integrations.offersAndroid(hasDeviceKey: true))
        Host.noted("mac")
        #expect(Integrations.offersScreen)
        #expect(!Integrations.offersAndroid(hasDeviceKey: false))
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
}

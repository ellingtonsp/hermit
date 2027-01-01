import Foundation
import Testing
@testable import Hermit

@MainActor
struct DashboardTransportTests {
    @Test func privateHTTPNeedsOriginApproval() throws {
        let address = "http://bot.tail1.ts.net:8080"
        #expect(throws: ServerAddress.Problem.self) {
            try DashboardSetup.validatedAddress(address, approvedHTTPOrigin: nil)
        }
        let base = try DashboardSetup.validatedAddress(address, approvedHTTPOrigin: address)
        #expect(base.absoluteString == address)
        #expect(throws: ServerAddress.Problem.self) {
            try DashboardSetup.validatedAddress("http://example.com", approvedHTTPOrigin: "http://example.com:80")
        }
        #expect(throws: ServerAddress.Problem.self) {
            try DashboardSetup.validatedAddress("http://bot.tail1.ts.net:8081", approvedHTTPOrigin: address)
        }
        #expect(try DashboardSetup.validatedAddress("bot.tail1.ts.net:8080", approvedHTTPOrigin: nil).scheme == "https")
    }

    @Test func socketUsesTheApprovedTransportAndPreservesPrefix() throws {
        for (scheme, socketScheme) in [("https", "wss"), ("http", "ws")] {
            let base = URL(string: "\(scheme)://bot.local:8080/dashboard")!
            let url = try DashboardSetup.webSocketURL(base, ticket: "ticket&value=1")
            #expect(url.scheme == socketScheme)
            #expect(url.port == 8080)
            #expect(url.path == "/dashboard/api/ws")
            #expect(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems == [.init(name: "ticket", value: "ticket&value=1")])
        }
    }

    @Test func returnedHTTPRequiresItsOwnApprovalWhenOriginChanges() throws {
        let approved = "http://bot.local:8080"
        #expect(try !DashboardSetup.needsPairingApproval(approved, dashboard: approved, approvedHTTPOrigin: approved))
        #expect(try DashboardSetup.needsPairingApproval("http://bot.local:8650", dashboard: approved, approvedHTTPOrigin: approved))
        #expect(try DashboardSetup.needsPairingApproval("http://other.local:8080", dashboard: approved, approvedHTTPOrigin: approved))
        #expect(try DashboardSetup.needsPairingApproval(approved, dashboard: approved, approvedHTTPOrigin: nil))
        #expect(throws: ServerAddress.Problem.self) {
            try DashboardSetup.needsPairingApproval("http://example.com", dashboard: approved, approvedHTTPOrigin: nil)
        }
        #expect(try !DashboardSetup.needsPairingApproval("https://bot.local:8444", dashboard: approved, approvedHTTPOrigin: nil))
    }

    /// The address is a bot's word for it, and the pairing code goes there.
    @Test func anAddressThatIsntTheDashboardsOwnWaitsForTheOwner() throws {
        func waits(_ found: String, _ dashboard: String) throws -> Bool {
            try DashboardSetup.needsPairingApproval(found, dashboard: dashboard, approvedHTTPOrigin: nil)
        }
        #expect(try !waits("https://mac.tail1.ts.net:8444", "https://mac.tail1.ts.net"))
        #expect(try !waits("https://mac.tail1.ts.net:8444", " Dash.tail1.ts.net/ui "))
        #expect(try !waits("https://hermes.example.com:8444", "https://hermes.example.com"))
        // Someone else's tailnet can be open to everyone, so its name proves nothing.
        #expect(try waits("https://mac.tail2.ts.net:8444", "https://mac.tail1.ts.net"))
        #expect(try waits("https://mac.tail1.ts.net:8444", "https://hermes.example.com"))
        #expect(try waits("https://other.example.com", "https://hermes.example.com"))
        #expect(try waits("https://mac.tail1.ts.net.example.com", "https://mac.tail1.ts.net"))
        #expect(try waits("https://x.mac.tail1.ts.net", "https://mac.tail1.ts.net"))
        // The part before an @ is a user name, not the host, and is refused outright.
        #expect(throws: ServerAddress.Problem.self) { try waits("https://mac.tail1.ts.net@example.com", "https://mac.tail1.ts.net") }
        #expect(!DashboardSetup.isSameServer("https://mac.tail1.ts.net@example.com", as: "https://mac.tail1.ts.net"))
    }

    /// Only an ordinary command on that computer, whichever way Hermes describes it.
    @Test func onlyAnOrdinaryCommandIsOffered() {
        let gateway: [String: Any] = ["kind": "approval", "command": "rm -rf ./old", "runs_on": "local"]
        let early: [String: Any] = ["command": "rm -rf ./old", "pattern_keys": ["recursive delete"]]
        func offers(_ base: [String: Any], _ extra: [String: Any] = [:]) -> Bool {
            DashboardSetup.canOffer(base.merging(extra) { $1 })
        }
        #expect(offers(gateway))
        #expect(offers(gateway, ["effect": NSNull(), "jobs": NSNull()]))
        #expect(offers(early))
        #expect(offers(early, ["pattern_keys": ["tirith:curl_pipe_shell", "pipe remote content to shell"]]))
        for extra: [String: Any] in [["jobs": [["index": 1]]], ["effect": ["to": "someone"]], ["file_diff": ["path": "a"]], ["edit": ["path": "a"]],
                                     ["approval_kind": "schedule"], ["kind": "access"], ["kind": "something new"], ["command": " "],
                                     ["command": "execute_code <<'PY'\n1\nPY"]] {
            #expect(!offers(gateway, extra), "\(extra)")
            #expect(!offers(early, extra), "\(extra)")
        }
        for place in ["ssh", "docker", "device"] { #expect(!offers(gateway, ["runs_on": place])) }
        for rule in ["cua:type:background", "plugin_rule:send a message", "execute_code", "protected_instruction_file", "ssh_config_write", "mcp_elicitation"] {
            #expect(!offers(early, ["pattern_keys": [rule]]), "\(rule)")
        }
        // A tool's own request on current Hermes names no machine and no rule.
        #expect(!DashboardSetup.canOffer(["kind": "approval", "command": "computer_use: set_value"]))
        #expect(!DashboardSetup.canOffer(nil))
    }

    @Test func charactersThatHideAreSpelledOut() {
        #expect(DashboardSetup.visible("echo \u{202E}fdp\u{200B}\r") == #"echo \u{202E}fdp\u{200B}\u{D}"#)
        #expect(DashboardSetup.visible("a\u{A0}b\u{3164}c\u{E0041}") == #"a\u{A0}b\u{3164}c\u{E0041}"#)
        #expect(DashboardSetup.visible("printf 'é 日本 🙂'\n\tls") == "printf 'é 日本 🙂'\n\tls")
    }

    @Test func anAddressOnlyGoesWithTheCodeAfterIt() {
        #expect(DashboardSetup.result(in: "Address: http://a.local\nAddress: http://b.local\nCode: AB23-CD45")?.address == "http://b.local")
        #expect(DashboardSetup.result(in: "Code: AB23-CD45\nAddress: http://a.local") == nil)
        #expect(DashboardSetup.result(in: ["output": "Address: http://a.local:8650\n  Code: AB23-CD45\n", "exit_code": 0] as [String: Any])
            == .init(address: "http://a.local:8650", code: "AB23-CD45"))
    }

    @Test func readsHTTPSetupOutput() {
        let found = DashboardSetup.result(in: #"{"output":"Address: http://bot.local:8650\nCode: AB23-CD45\n"}"#)
        #expect(found?.address == "http://bot.local:8650")
        #expect(found?.code == "AB23-CD45")
    }
}

/// Run against scripts/test-dashboard-server.py with TEST_RUNNER_HERMIT_TEST_DASHBOARD_BASE set.
@MainActor @Suite(.serialized)
struct DashboardTransportLiveTests {
    nonisolated static let address = ProcessInfo.processInfo.environment["HERMIT_TEST_DASHBOARD_BASE"]

    private func run(_ setup: DashboardSetup, mode: String) async throws -> DashboardSetup.PairingResult {
        let base = try #require(Self.address)
        let task = Task {
            try await setup.prepare(address: base + "/" + mode, username: "tester", password: "synthetic",
                                    approvedHTTPOrigin: base)
        }
        let approver = Task {
            while !Task.isCancelled {
                if let approval = setup.approval { setup.answer(approval, allow: true); return }
                try? await Task.sleep(for: .milliseconds(10))
            }
        }
        defer { approver.cancel() }
        return try await task.value
    }

    @Test(.enabled(if: address != nil)) func realLoginCookieTicketSocketApprovalAndRetry() async throws {
        let setup = DashboardSetup()
        let first = try await run(setup, mode: "ok")
        #expect(first.address == Self.address)
        #expect(first.code == "AB23-CD45")
        #expect(setup.approval == nil)
        // A second run must not reuse the previous result, session ID, ticket or cookies.
        let second = try await run(setup, mode: "different")
        #expect(second.address != first.address)
        #expect(try DashboardSetup.needsPairingApproval(second.address, dashboard: Self.address ?? "", approvedHTTPOrigin: Self.address))
    }

    @Test(.enabled(if: address != nil)) func redirectsDoNotReceiveCredentialsOrTickets() async throws {
        for mode in ["loginredirect", "wsredirect"] {
            do {
                _ = try await run(DashboardSetup(), mode: mode)
                Issue.record("A redirected dashboard must fail")
            } catch {}
        }
        let (data, _) = try await URLSession.shared.data(from: URL(string: Self.address! + "/audit")!)
        #expect((try JSONSerialization.jsonObject(with: data) as? [String: Int])?["leaks"] == 0)
    }

    @Test(.enabled(if: address != nil)) func differentPairingOriginWaitsForConsentAndClosedSocketIsActionable() async throws {
        let setup = DashboardSetup(), store = AppStore()
        let task = Task {
            await setup.start(address: Self.address! + "/different", username: "tester", password: "synthetic",
                              store: store, approvedHTTPOrigin: Self.address)
        }
        let approver = Task {
            while !Task.isCancelled {
                if let approval = setup.approval { setup.answer(approval, allow: true); return }
                try? await Task.sleep(for: .milliseconds(10))
            }
        }
        await task.value
        approver.cancel()
        #expect(setup.pendingPairing != nil)
        #expect(!setup.completed)
        #expect(setup.errorText == nil)
        await setup.connectPending(store: store, approvedHTTPOrigin: nil)
        #expect(setup.errorText?.contains("Allow HTTP") == true)
        await setup.start(address: Self.address! + "/closed", username: "tester", password: "synthetic",
                          store: store, approvedHTTPOrigin: Self.address)
        #expect(setup.pendingPairing == nil)
        #expect(setup.errorText?.contains("WebSockets") == true)
        #expect(!setup.isWorking)
    }

    // MARK: How each Hermes asks

    /// What the dashboard was told.
    private func answers(_ mode: String) async throws -> String {
        let (data, _) = try await URLSession.shared.data(from: URL(string: try #require(Self.address) + "/answers/" + mode)!)
        return String(decoding: try JSONSerialization.data(withJSONObject: JSONSerialization.jsonObject(with: data)), as: UTF8.self)
    }

    private func wait(_ until: () -> Bool) async throws {
        for _ in 0..<1000 where !until() { try await Task.sleep(for: .milliseconds(5)) }
        #expect(until())
    }

    /// Runs a scenario, allowing each approval as it comes up. Returns the commands shown, in order, and what the
    /// dashboard was told.
    private func scenario(_ mode: String, hold: Duration = .zero) async throws -> (shown: [String], answers: String) {
        let setup = DashboardSetup(), base = try #require(Self.address)
        var shown: [String] = []
        let approver = Task {
            while !Task.isCancelled {
                if let approval = setup.approval, setup.answering == nil {
                    if shown.last != approval.command {
                        shown.append(approval.command)
                        try? await Task.sleep(for: hold)
                    }
                    if setup.approval == approval { setup.answer(approval, allow: true) }
                }
                try? await Task.sleep(for: .milliseconds(5))
            }
        }
        defer { approver.cancel() }
        let found = try await setup.prepare(address: base + "/" + mode, username: "tester", password: "synthetic", approvedHTTPOrigin: base)
        #expect(found == .init(address: base, code: "AB23-CD45"))
        return (shown, try await answers(mode))
    }

    /// Runs a scenario that should end setup, and returns what the person reads.
    private func ending(_ mode: String) async throws -> String {
        do {
            _ = try await scenario(mode)
            Issue.record("\(mode) must end setup")
            return ""
        } catch let error as APIError { return error.message }
    }

    @Test(.enabled(if: address != nil), arguments: ["gateway", "legacy", "early"])
    func anApprovalIsShownAndAllowedOnce(wire: String) async throws {
        let run = try await scenario(wire + "-ok")
        #expect(run.shown == ["synthetic one"])
        #expect(run.answers == #"[{"one":"once"}]"#)
    }

    @Test(.enabled(if: address != nil), arguments: ["gateway", "legacy"])
    func aSecondApprovalWaitsItsTurn(wire: String) async throws {
        let run = try await scenario(wire + "-two", hold: .milliseconds(300))
        #expect(run.shown == ["synthetic one", "synthetic two"])
        #expect(run.answers == #"[{"one":"once"},{"two":"once"}]"#)
    }

    @Test(.enabled(if: address != nil), arguments: ["gateway", "legacy"])
    func aListOfJobsIsDeniedUnseen(wire: String) async throws {
        let run = try await scenario(wire + "-jobs")
        #expect(run.shown.isEmpty)
        #expect(run.answers == #"[{"jobs":"deny"}]"#)
    }

    /// Setup says so when the bot gives up, rather than waiting ten minutes.
    @Test(.enabled(if: address != nil), arguments: ["gateway", "legacy"])
    func aCommandForAnotherMachineIsDeniedAndSaidSo(wire: String) async throws {
        #expect(try await ending(wire + "-remote").hasPrefix("Your bot asked for something Hermit can't show here"))
        #expect(try await answers(wire + "-remote") == #"[{"one":"deny"}]"#)
    }

    @Test(.enabled(if: address != nil), arguments: ["gateway", "legacy"])
    func oneSettledElsewhereLeavesTheScreen(wire: String) async throws {
        let run = try await scenario(wire + "-settled", hold: .milliseconds(700))
        #expect(run.shown == ["synthetic one", "synthetic two"])
        #expect(run.answers == #"[{"two":"once"}]"#)
    }

    /// A tap that lands after the card changed is for the old one, and nobody asked about the new one yet.
    @Test(.enabled(if: address != nil), arguments: ["gateway", "legacy"])
    func anAnswerToAnApprovalThatLeftSendsNothing(wire: String) async throws {
        let setup = DashboardSetup(), base = try #require(Self.address), mode = wire + "-settled"
        let run = Task { try await setup.prepare(address: base + "/" + mode, username: "tester", password: "synthetic", approvedHTTPOrigin: base) }
        try await wait { setup.approval != nil }
        let first = try #require(setup.approval)
        try await wait { setup.approval?.command == "synthetic two" }
        setup.answer(first, allow: true)
        #expect(setup.answering == nil)
        try await Task.sleep(for: .milliseconds(200))
        #expect(try await answers(mode) == "[]")
        setup.answer(try #require(setup.approval), allow: true)
        _ = try await run.value
    }

    /// The card comes back, and a second tap goes through.
    @Test(.enabled(if: address != nil)) func aRefusedAnswerIsNotTakenAsGiven() async throws {
        let run = try await scenario("gateway-refused")
        #expect(run.answers == #"["refused",{"one":"once"}]"#)
    }

    /// Another chat's request gets no reply, and one for a window gets "not here" from Hermes that knows it.
    @Test(.enabled(if: address != nil), arguments: [("gateway", #"[{"srq-window":4404}]"#), ("legacy", #"[{"srq-window":4404}]"#), ("early", "[]")])
    func aRequestHermitCantShowIsLeftToOthers(wire: String, told: String) async throws {
        let run = try await scenario(wire + "-unknown")
        #expect(run.shown.isEmpty)
        #expect(run.answers == told)
    }

    /// The command, what the tool was given, another chat's output and a lone address all look like the result.
    @Test(.enabled(if: address != nil), arguments: ["gateway", "legacy"])
    func pairingDetailsOnlyComeFromThisChatsOutput(wire: String) async throws {
        let run = try await scenario(wire + "-bait")
        #expect(run.shown == ["Address: http://127.0.0.1:9\nCode: BA2T-BA2T"])
    }

    @Test(.enabled(if: address != nil), arguments: [
        ("gateway-question", "Your bot has a question."), ("legacy-question", "Your bot has a question."),
        ("legacy-connection", "Your bot needs something"), ("legacy-secret", "Your bot needs something"),
        ("legacy-sudo", "Your bot needs something"), ("legacy-password", "Your bot needs something"),
        ("gateway-gap", "Hermit lost touch with your bot."), ("old-noid", "Hermes on that computer is too old")])
    func whatHermitCantDoEndsSetupAtOnce(mode: String, says: String) async throws {
        #expect(try await ending(mode).hasPrefix(says))
        #expect(try await answers(mode) == "[]")
    }

    @Test(.enabled(if: address != nil)) func anOldHermesIsDeniedAndAskedToUpdate() async throws {
        #expect(try await ending("old-ok").hasPrefix("Hermes on that computer is too old"))
        try await Task.sleep(for: .milliseconds(200))
        #expect(try await answers("old-ok") == #"[{"one":"deny"}]"#)
    }

    // MARK: Closing the screen

    private func claims() async throws -> Int? {
        let (data, _) = try await URLSession.shared.data(from: URL(string: try #require(Self.address) + "/audit")!)
        return (try JSONSerialization.jsonObject(with: data) as? [String: Int])?["claims"]
    }

    @Test(.enabled(if: address != nil)) func closingStopsSetup() async throws {
        let setup = DashboardSetup(), base = try #require(Self.address), before = try await claims()
        let run = Task { await setup.start(address: base + "/gateway-wait", username: "tester", password: "synthetic", store: AppStore(), approvedHTTPOrigin: base) }
        try await wait { setup.status == "Your bot is installing Hermit" }
        try await Task.sleep(for: .milliseconds(200))
        run.cancel()
        try await wait { !setup.isWorking }
        try await Task.sleep(for: .milliseconds(200))
        #expect(try await answers("gateway-wait") == #"["closed"]"#)
        #expect(try await claims() == before)
        #expect(!setup.completed)
    }

    /// The code works once, so a claim that has left is heard out. The stand-in turns this one down after a second.
    @Test(.enabled(if: address != nil)) func closingDuringAClaimLetsItFinish() async throws {
        let setup = DashboardSetup(), base = try #require(Self.address)
        let run = Task { await setup.start(address: base + "/slowclaim", username: "tester", password: "synthetic", store: AppStore(), approvedHTTPOrigin: base) }
        try await wait { setup.approval != nil }
        setup.answer(try #require(setup.approval), allow: true)
        try await wait { setup.status == "Connecting" }
        try await Task.sleep(for: .milliseconds(200))
        run.cancel()
        await run.value
        #expect(setup.errorText?.hasPrefix("That code didn't work") == true)
    }
}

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

    /// Setup's own screen can't show a list of jobs, and a bare Allow there would save them all.
    @Test func jobsProposedDuringSetupAreNotOffered() {
        #expect(DashboardSetup.listsJobs(["jobs": [["index": 1]]]))
        #expect(DashboardSetup.listsJobs(["jobs": "unreadable"]))
        #expect(!DashboardSetup.listsJobs(["command": "hermes hermit setup", "jobs": NSNull()]))
        #expect(!DashboardSetup.listsJobs(["jobs": [Any]()]))
        #expect(!DashboardSetup.listsJobs(nil))
    }

    @Test func whatTheScreenCantPutFairlyIsDenied() {
        #expect(DashboardSetup.mustDeny(["jobs": [["index": 1]]]))
        #expect(DashboardSetup.mustDeny(["kind": "access", "path": "/"]))
        #expect(DashboardSetup.mustDeny(["kind": "approval", "approval_kind": "network"]))
        // The dashboard's translation for old apps leaves the jobs out.
        #expect(DashboardSetup.mustDeny(["command": "true"], serverRequest: "relay-prompt-1"))
        #expect(!DashboardSetup.mustDeny(["command": "true"], serverRequest: "srq-1"))
        #expect(!DashboardSetup.mustDeny(["kind": "approval", "command": "true"]))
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
        _ = try await setup.prepare(address: base + "/" + mode, username: "tester", password: "synthetic", approvedHTTPOrigin: base)
        let (data, _) = try await URLSession.shared.data(from: URL(string: base + "/answers/" + mode)!)
        let answers = try JSONSerialization.jsonObject(with: data)
        return (shown, String(decoding: try JSONSerialization.data(withJSONObject: answers), as: UTF8.self))
    }

    @Test(.enabled(if: address != nil), arguments: ["gateway", "legacy", "event", "noid"])
    func anApprovalIsShownAndAllowedOnce(wire: String) async throws {
        let run = try await scenario(wire + "-ok")
        #expect(run.shown == ["synthetic one"])
        #expect(run.answers == #"[{"one":"once"}]"#)
    }

    @Test(.enabled(if: address != nil), arguments: ["gateway", "legacy", "event"])
    func aSecondApprovalWaitsItsTurn(wire: String) async throws {
        let run = try await scenario(wire + "-two", hold: .milliseconds(300))
        #expect(run.shown == ["synthetic one", "synthetic two"])
        #expect(run.answers == #"[{"one":"once"},{"two":"once"}]"#)
    }

    /// With no IDs, an Allow could land on the one that isn't shown.
    @Test(.enabled(if: address != nil)) func twoApprovalsWithoutIDsAreBothDenied() async throws {
        let run = try await scenario("noid-two", hold: .milliseconds(300))
        #expect(run.answers == #"[{"one":"deny"},{"two":"deny"}]"#)
    }

    @Test(.enabled(if: address != nil), arguments: ["gateway", "legacy", "event"])
    func aListOfJobsIsDeniedUnseen(wire: String) async throws {
        let run = try await scenario(wire + "-jobs")
        #expect(run.shown.isEmpty)
        #expect(run.answers == #"[{"jobs":"deny"}]"#)
    }

    @Test(.enabled(if: address != nil), arguments: ["gateway", "legacy", "event", "noid"])
    func oneSettledElsewhereLeavesTheScreen(wire: String) async throws {
        let run = try await scenario(wire + "-settled", hold: .milliseconds(700))
        #expect(run.shown == ["synthetic one", "synthetic two"])
        #expect(run.answers == #"[{"two":"once"}]"#)
    }

    /// The card comes back, and a second tap goes through.
    @Test(.enabled(if: address != nil), arguments: ["gateway", "event"])
    func aRefusedAnswerIsNotTakenAsGiven(wire: String) async throws {
        let run = try await scenario(wire + "-refused")
        #expect(run.answers == #"["refused",{"one":"once"}]"#)
    }

    /// Another chat's request and a notice get no reply. The bot hears at once that Hermit can't take a password.
    @Test(.enabled(if: address != nil), arguments: ["gateway", "legacy"])
    func aRequestHermitDoesntKnowIsTurnedDown(wire: String) async throws {
        let run = try await scenario(wire + "-unknown")
        #expect(run.shown.isEmpty)
        #expect(run.answers == #"[{"srq-sudo":-32601}]"#)
    }

    @Test(.enabled(if: address != nil), arguments: ["gateway", "legacy", "event"])
    func aQuestionEndsSetup(wire: String) async throws {
        do {
            _ = try await scenario(wire + "-question")
            Issue.record("A question must end setup")
        } catch let error as APIError {
            #expect(error.message.hasPrefix("Your bot has a question."))
        }
    }
}

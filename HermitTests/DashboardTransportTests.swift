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
        #expect(try !DashboardSetup.needsPairingApproval(approved, approvedHTTPOrigin: approved))
        #expect(try DashboardSetup.needsPairingApproval("http://bot.local:8650", approvedHTTPOrigin: approved))
        #expect(try DashboardSetup.needsPairingApproval("http://other.local:8080", approvedHTTPOrigin: approved))
        #expect(try DashboardSetup.needsPairingApproval(approved, approvedHTTPOrigin: nil))
        #expect(throws: ServerAddress.Problem.self) {
            try DashboardSetup.needsPairingApproval("http://example.com", approvedHTTPOrigin: nil)
        }
        #expect(try !DashboardSetup.needsPairingApproval("https://bot.local:8444", approvedHTTPOrigin: nil))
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
                if setup.approval != nil { setup.answer(allow: true); return }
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
        #expect(try DashboardSetup.needsPairingApproval(second.address, approvedHTTPOrigin: Self.address))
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
                if setup.approval != nil { setup.answer(allow: true); return }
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
}

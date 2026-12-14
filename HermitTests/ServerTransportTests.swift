import Foundation
import Testing
@testable import Hermit

struct ServerTransportTests {
    @Test func httpsRemainsTheDefault() throws {
        #expect(SetupReply.address("bot.tail1.ts.net") == "https://bot.tail1.ts.net:8444")
        #expect(try ServerAddress.validate("https://example.com").scheme == "https")
    }

    @Test func explicitHTTPPreservesAddressAndPort() {
        #expect(SetupReply.address("http://bot.tail1.ts.net") == "http://bot.tail1.ts.net")
        #expect(SetupReply.address("http://100.64.1.2:8650/") == "http://100.64.1.2:8650")
        let found = SetupReply.find(in: "Docs: https://example.com\nAddress: http://bot.tail1.ts.net:8650\nCode: AB2C-D3EF")
        #expect(found.address == "http://bot.tail1.ts.net:8650")
        #expect(found.code == "AB2C-D3EF")
    }

    @Test(arguments: ["100.64.0.1", "100.127.255.254", "10.1.2.3", "172.16.0.1", "172.31.255.254", "192.168.1.2", "127.0.0.1", "[::1]", "[fd7a:115c:a1e0::1]", "bot.tail1.ts.net", "bot.local", "bot"])
    func privateHTTPRequiresMatchingApproval(host: String) throws {
        let address = "http://\(host):8650"
        let url = try #require(URL(string: address))
        #expect(throws: ServerAddress.Problem.self) { try ServerAddress.validate(address) }
        #expect(try ServerAddress.validate(address, approvedHTTPOrigin: ServerAddress.origin(url)) == url)
        #expect(throws: ServerAddress.Problem.self) { try ServerAddress.validate(address, approvedHTTPOrigin: "http://another:8650") }
    }

    @Test(arguments: ["100.63.255.255", "100.128.0.1", "172.15.255.255", "172.32.0.1", "8.8.8.8", "example.com", "bot.ts.net.example.com", "[2001:4860:4860::8888]", "2130706433", "0x08080808"])
    func publicHTTPIsRejectedEvenWithApproval(host: String) throws {
        let url = try #require(URL(string: "http://\(host)"))
        #expect(throws: ServerAddress.Problem.self) { try ServerAddress.validate(url.absoluteString, approvedHTTPOrigin: ServerAddress.origin(url)) }
    }

    @Test(arguments: ["ftp://bot.local", "https://user:secret@bot.local", "https://bot.local?key=x", "https://bot.local#fragment", "https://", "http://bot.local:99999"])
    func malformedServerAddressesAreRejected(address: String) {
        #expect(throws: ServerAddress.Problem.self) { try ServerAddress.validate(address) }
    }

    @Test func pairingCannotDowngradeOrChangeHTTPOrigin() throws {
        let https = try #require(URL(string: "https://bot.local:8444"))
        let http = try #require(URL(string: "http://bot.local:8650"))
        #expect(!ServerAddress.acceptsReply(http, from: https))
        #expect(ServerAddress.acceptsReply(http, from: http))
        #expect(!ServerAddress.acceptsReply(URL(string: "http://bot.local:8651")!, from: http))
        #expect(!ServerAddress.acceptsReply(URL(string: "http://other.local:8650")!, from: http))
    }

    @Test func redirectsKeepCredentialsAtTheOriginalOrigin() {
        let https = URL(string: "https://bot.local/a")!
        #expect(ServerRedirectGuard.allows(from: https, to: URL(string: "https://bot.local/b")!))
        #expect(!ServerRedirectGuard.allows(from: https, to: URL(string: "http://bot.local/b")!))
        #expect(!ServerRedirectGuard.allows(from: https, to: URL(string: "https://other.local/b")!))
        #expect(!ServerRedirectGuard.allows(from: https, to: URL(string: "https://bot.local:444/b")!))
    }

    @MainActor @Test func pairingRejectsHTTPBeforeAnyNetworkRequest() async {
        let store = AppStore()
        let pairing = PairingCode(url: "http://bot.local:8650", bots: [.init(profile: "demo", key: "synthetic")])
        do {
            try await store.pair(pairing)
            Issue.record("Unapproved HTTP must fail")
        } catch ServerAddress.Problem.approvalRequired {} catch { Issue.record("Unexpected error: \(error)") }
        do {
            try await store.claim(address: "http://bot.local:8650", code: "AB2C-D3EF")
            Issue.record("Unapproved HTTP claim must fail")
        } catch ServerAddress.Problem.approvalRequired {} catch { Issue.record("Unexpected error: \(error)") }
    }
}

struct HTTPTransportLiveTests {
    nonisolated static let address = ProcessInfo.processInfo.environment["HERMIT_TEST_HTTP_BASE"]
    @Test(.enabled(if: address != nil)) func realHTTPHealthStreamingAndRedirectPolicy() async throws {
        let base = try #require(URL(string: Self.address ?? ""))
        try await HermesAPI(baseURL: base, profile: "default", key: "synthetic").health()
        let (bytes, _) = try await ServerTransport.session.bytes(from: base.appending(path: "stream"))
        var lines: [String] = []
        for try await line in bytes.lines { lines.append(line) }
        #expect(lines.contains("data: ready"))
        #expect(lines.contains("data: done"))
        let (_, response) = try await ServerTransport.session.data(from: base.appending(path: "redirect"))
        #expect((response as? HTTPURLResponse)?.statusCode == 302)
        #expect(response.url?.host() == base.host())
    }
}

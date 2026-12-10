import Foundation
import Testing
@testable import Hermit

struct TerminalHostTests {
    @Test func anAddressLeavesOutWhatsUsual() {
        #expect(TerminalHost(kind: .ssh, host: "box", user: "me", port: 22).address == "me@box")
        #expect(TerminalHost(kind: .mosh, host: "box", user: "", port: 2200).address == "box:2200")
        #expect(TerminalHost(kind: .local).address == "This \(Host.name)")
    }

    @Test func herdrAgentsReadBusiestFirst() {
        #expect(HerdrStatus(agents: 8, counts: ["done": 4, "idle": 2, "working": 1, "blocked": 1]).line
                == "1 working · 1 blocked · 4 done · 2 idle")
        #expect(HerdrStatus(agents: 0, counts: [:]).line == nil)
    }

    @Test func aSavedConnectionReadsFromTheMac() throws {
        let json = #"{"id":"1e06098d8b39","name":"Mini","kind":"mosh","host":"mini.ts.net","user":"alex","port":22,"mux":"herdr","session":""}"#
        let host = try JSONDecoder().decode(TerminalHost.self, from: Data(json.utf8))
        #expect(host.kind == .mosh)
        #expect(host.mux == .herdr)
        #expect(host.address == "alex@mini.ts.net")
    }
}

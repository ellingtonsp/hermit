import Testing
@testable import Hermit

@Suite struct WhatsNewTests {
    @Test func newsAboutTheMacStaysOnTheMac() {
        #expect(WhatsNew.due(after: 54, upTo: 56, onMac: true).map(\.build) == [56, 55])
        // Build 55 was all about the Mac, so an iPhone skips it.
        #expect(WhatsNew.due(after: 54, upTo: 56, onMac: false).map(\.build) == [56])
        #expect(WhatsNew.due(after: 56, upTo: 56, onMac: true).isEmpty)
    }
}

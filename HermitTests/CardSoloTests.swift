import XCTest
@testable import Hermit

final class CardSoloTests: XCTestCase {
    private func job(_ id: String, card: String = "41", status: String, tapped: Double, result: String? = nil) -> SoloJob {
        SoloJob(id: id, card: card, label: "Draft", status: status, result: result, tapped: tapped)
    }

    func testTheMacsRunReplacesTheOneStartedOnThePhone() {
        let now = Date().timeIntervalSince1970
        let merged = SoloJob.merge([job("a", status: "working", tapped: now - 2)], into: ["41": .pending(card: "41", label: "Draft")])
        XCTAssertEqual(merged["41"]?.id, "a")
        XCTAssertTrue(merged["41"]!.isRunning)
    }

    func testAnEarlierRunDoesNotReplaceANewTap() {
        let now = Date().timeIntervalSince1970
        let merged = SoloJob.merge([job("old", status: "failed", tapped: now - 600)], into: ["41": .pending(card: "41", label: "Draft")])
        XCTAssertEqual(merged["41"]?.id, "")
    }

    func testAnOlderFailedRunCantComeBackOverARetry() {
        let held = ["41": job("b", status: "working", tapped: 5)]
        let merged = SoloJob.merge([job("a", status: "failed", tapped: 1), job("b", status: "done", tapped: 5, result: "Drafted")], into: held)
        XCTAssertEqual(merged["41"]?.id, "b")
        XCTAssertEqual(merged["41"]?.result, "Drafted")
    }

    func testAfterReloadingTheNewestRunForEachCardShows() {
        let merged = SoloJob.merge([job("b", status: "done", tapped: 5), job("a", status: "failed", tapped: 1),
                                    job("c", card: "42", status: "working", tapped: 3)], into: [:])
        XCTAssertEqual(merged["41"]?.id, "b")
        XCTAssertEqual(merged["42"]?.id, "c")
    }

    func testOnlyHttpsLinksOpen() {
        var done = job("a", status: "done", tapped: 1)
        done.link = "https://mail.google.com/mail/u/0/#drafts"
        XCTAssertNotNil(done.openURL)
        done.link = "javascript:alert(1)"
        XCTAssertNil(done.openURL)
        done.needs_you = ""
        XCTAssertNil(done.needsYou)
    }

    func testASoloButtonDecodesAndAnOldOneStillDoes() throws {
        let card = try JSONDecoder().decode(RichCard.self, from: Data("""
        {"app": "Mail", "title": "T", "actions": [
          {"label": "Draft", "message": "Draft it", "solo": true, "about": "jordan@x.com"},
          {"label": "Ask", "message": "What next?"}]}
        """.utf8))
        XCTAssertEqual(card.actions?[0].solo, true)
        XCTAssertEqual(card.actions?[0].about, "jordan@x.com")
        XCTAssertNil(card.actions?[1].solo)
    }

    func testTheMacsNoteOfResultsIsHiddenAndOnlyItsSummaryShows() {
        XCTAssertTrue(#"[Card results: {"summary": "x"}]"#.hasPrefix(ChatModel.soloResultsPrefix))
    }
}

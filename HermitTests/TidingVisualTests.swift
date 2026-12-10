import Foundation
import Testing
@testable import Hermit

struct TidingVisualTests {
    private func card(_ extra: String) throws -> Tidings.Card {
        try JSONDecoder().decode(Tidings.Card.self, from: Data(#"{"id": "1", "kind": "headsup", "title": "T"\#(extra)}"#.utf8))
    }

    @Test func aBadPictureNeverStopsTheCard() throws {
        let broken = try card(#", "visual": {"type": 7}, "image": "nope", "urgent": "yes""#)
        #expect(broken.visual == nil && broken.image == nil && broken.urgent == nil)
        #expect(broken.title == "T")
    }

    @Test func aClashDecodesAndKnowsItCanBeDrawn() throws {
        let clash = try card(#", "urgent": true, "visual": {"type": "timeline", "day": "Thu", "blocks": [{"label": "A", "start": "17:00", "end": "18:00"}, {"label": "B", "start": "17:30", "end": "19:30"}]}"#)
        #expect(clash.urgent == true)
        #expect(clash.visual?.drawable == true)
        #expect(TidingVisual.minutes("17:30") == 1050)
        #expect(TidingVisualView.duration(90) == "1 h 30 min")
    }

    @Test func aShapeMissingWhatItNeedsIsLeftOff() throws {
        #expect(try card(#", "visual": {"type": "choice", "options": [{"label": "Only one"}]}"#).visual?.drawable == false)
        #expect(try card(#", "visual": {"type": "date", "date": "soon"}"#).visual?.drawable == false)
    }

    @Test func countdownsAreWorkedOutOnTheDevice() {
        let now = Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 2, hour: 9))!
        let day = { (d: Int) in Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: d))! }
        #expect(TidingVisualView.countdown(to: day(2), from: now) == "Today")
        #expect(TidingVisualView.countdown(to: day(3), from: now) == "Tomorrow")
        #expect(TidingVisualView.countdown(to: day(6), from: now) == "In 4 days")
    }
}

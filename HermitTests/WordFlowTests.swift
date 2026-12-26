import Foundation
import Testing
@testable import Hermit

struct WordFlowTests {
    @Test func newWordsFlowFromWhereTheyStart() {
        var flow = WordFlow()
        let step1 = flow.change(from: "Type here. ", to: "Type here. I'm really fond")
        #expect(step1 == .flow)
        #expect(flow.shown == 11)
        #expect(flow.opacity(at: 5) == 1)
        #expect(flow.opacity(at: 11) == 1)
        #expect(flow.opacity(at: 13) == 0.5)
        #expect(flow.opacity(at: 20) == 0)
        #expect(flow.laidOut == 15)
    }

    @Test func itKeepsPaceAndCatchesUp() {
        var flow = WordFlow()
        _ = flow.change(from: "", to: String(repeating: "a", count: 30))
        let step2 = flow.advance(0.1)
        #expect(step2)
        #expect(flow.shown == 10)
        // A long stretch landing at once is mostly in within a second, not ten.
        _ = flow.change(from: "", to: String(repeating: "a", count: 300))
        var seconds = 0.0
        while flow.advance(1.0 / 60) { seconds += 1.0 / 60 }
        #expect(seconds > 0.6 && seconds < 2)
        #expect(!flow.isFlowing)
        #expect(flow.opacity(at: 299) == 1)
    }

    @Test func wordsStillComingInAreNotShownEarly() {
        var flow = WordFlow()
        _ = flow.change(from: "", to: "one two three")
        _ = flow.advance(0.1)
        let step3 = flow.change(from: "one two three", to: "one two three four")
        #expect(step3 == .flow)
        #expect(flow.shown == 4)
    }

    @Test func aChangedLastWordFlowsAgainFromTheChange() {
        var flow = WordFlow()
        let step4 = flow.change(from: "I'm really fawn", to: "I'm really fond of")
        #expect(step4 == .flow)
        #expect(flow.shown == 12)
    }

    @Test func aSecondLookFadesAndTakingWordsAwayJustShows() {
        var flow = WordFlow()
        let said = "so the thing I wanted to say is that we should probably meet on Tuesday afternoon"
        let step5 = flow.change(from: said, to: "So, the thing I wanted to say is that we should meet on Tuesday afternoon.")
        #expect(step5 == .fade)
        #expect(!flow.isFlowing)
        // A rewording that also brings more words: those still flow in.
        let longer = flow.change(from: said, to: "So, the thing I wanted to say is that we should probably meet on Tuesday afternoon, at the usual place.")
        #expect(longer == .fade)
        #expect(flow.isFlowing)
        #expect(flow.shown == Double((said as NSString).length))
        flow.finish()
        let step6 = flow.change(from: said, to: "")
        #expect(step6 == .show)
        let step7 = flow.change(from: said, to: String(said.dropLast(4)))
        #expect(step7 == .show)
    }
}

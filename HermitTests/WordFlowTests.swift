import Testing
@testable import Hermit

struct WordFlowTests {
    @Test func newWordsFlowFromWhereTheyStart() {
        var flow = WordFlow()
        #expect(flow.change(from: "Type here. ", to: "Type here. I'm really fond") == .flow)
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
        #expect(flow.advance(0.1))
        #expect(flow.shown == 6)
        // A long stretch landing at once is mostly in within a second, not ten.
        _ = flow.change(from: "", to: String(repeating: "a", count: 300))
        var seconds = 0.0
        while flow.advance(1.0 / 60) { seconds += 1.0 / 60 }
        #expect(seconds > 0.8 && seconds < 2.5)
        #expect(!flow.isFlowing)
        #expect(flow.opacity(at: 299) == 1)
    }

    @Test func wordsStillComingInAreNotShownEarly() {
        var flow = WordFlow()
        _ = flow.change(from: "", to: "one two three")
        _ = flow.advance(0.1)
        #expect(flow.change(from: "one two three", to: "one two three four") == .flow)
        #expect(flow.shown == 3)
    }

    @Test func aChangedLastWordFlowsAgainFromTheChange() {
        var flow = WordFlow()
        #expect(flow.change(from: "I'm really fawn", to: "I'm really fond of") == .flow)
        #expect(flow.shown == 12)
    }

    @Test func aSecondLookFadesAndTakingWordsAwayJustShows() {
        var flow = WordFlow()
        let said = "so the thing I wanted to say is that we should probably meet on Tuesday afternoon"
        #expect(flow.change(from: said, to: "So, the thing I wanted to say is that we should meet on Tuesday afternoon.") == .fade)
        #expect(!flow.isFlowing)
        #expect(flow.change(from: said, to: "") == .show)
        #expect(flow.change(from: said, to: String(said.dropLast(4))) == .show)
    }
}

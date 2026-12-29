import Testing
@testable import Hermit

@MainActor
struct NextMessageTests {
    @Test func aLoneSpaceOrTabInAnEmptyBoxTakesIt() {
        #expect(NextMessage.takes(" ", into: ""))
        #expect(NextMessage.takes("\t", into: ""))
        #expect(!NextMessage.takes(" ", into: "Send"))
        #expect(!NextMessage.takes("S", into: ""))
        #expect(!NextMessage.takes(" hello", into: ""))
    }

    @Test func takingItPutsItInTheBoxAndNothingElse() {
        let box = Composer()
        box.suggestion = "Send it to Jordan"
        box.takeSuggestion()
        #expect(box.draft == "Send it to Jordan")
        #expect(box.suggestion == nil)
        box.draft = ""
        box.takeSuggestion()
        #expect(box.draft.isEmpty)
    }

    @Test func typingOverItLetsItGo() {
        let box = Composer()
        box.suggestion = "Send it to Jordan"
        box.draft = "W"
        #expect(box.suggestion == nil)
        box.draft = ""
        #expect(box.suggestion == nil)
    }

    @Test func aQuoteOrARewriteMeansTheBoxIsInUse() {
        let box = Composer()
        #expect(box.isBlank)
        box.replyingTo = "The draft"
        #expect(!box.isBlank)
        box.replyingTo = nil
        box.replacing = 4
        #expect(!box.isBlank)
    }
}

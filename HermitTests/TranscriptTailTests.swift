import Foundation
import Testing
@testable import Hermit

/// A reload asks for the newest rows and keeps the rest it already had.
@Suite struct TranscriptTailTests {
    private func rows(_ ids: ClosedRange<Int>, text: String = "hi") -> [TranscriptMessage] {
        ids.map { id in
            let json = #"{"id": \#(id), "role": "assistant", "content": "\#(text) \#(id)", "tool_calls": []}"#
            return try! JSONDecoder().decode(TranscriptMessage.self, from: Data(json.utf8))
        }
    }

    @Test func newRowsTakeTheEndsPlace() {
        let merged = ChatModel.merge(rows(1...100), tail: rows(51...110, text: "new"), asked: 60)
        #expect(merged?.map(\.id) == (1...110).map(String.init))
        // The newest rows win where the two overlap, so an edit near the end shows.
        #expect(merged?[60].content == "new 61")
    }

    @Test func rowsTakenOutAtTheEndAreGone() {
        // An undone turn: the Mac's newest rows end before what the phone had.
        let merged = ChatModel.merge(rows(1...100), tail: rows(31...90), asked: 60)
        #expect(merged?.map(\.id) == (1...90).map(String.init))
    }

    @Test func aGapMeansTheWholeTranscript() {
        #expect(ChatModel.merge(rows(1...100), tail: rows(171...230), asked: 60) == nil)
    }

    @Test func fewerThanAskedForIsTheWholeChat() {
        #expect(ChatModel.merge(rows(1...10), tail: rows(1...12), asked: 60)?.count == 12)
    }

    @Test func itKeepsNoMoreThanTheMacWouldSend() {
        let merged = ChatModel.merge(rows(1...500), tail: rows(481...540), asked: 60)
        #expect(merged?.count == ChatModel.transcriptLimit)
        #expect(merged?.last?.id == "540")
    }

    @Test func savedRowsReadBackTheSame() throws {
        let original = rows(1...3)
        let data = try JSONEncoder().encode(TranscriptPage(data: original))
        let back = try JSONDecoder().decode(TranscriptPage.self, from: data).data
        #expect(back.map(\.id) == original.map(\.id))
        #expect(back.map(\.content) == original.map(\.content))
    }
}

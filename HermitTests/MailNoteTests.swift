import Foundation
import Testing
@testable import Hermit

struct MailNoteTests {
    private func card(_ json: String) -> RichCard {
        RichCard.parse(toolResult: #"{"card": \#(json)}"#)!
    }

    @Test func aNoticeAboutMailFindsItsMessage() {
        let notice = card(#"{"title": "Dana wrote back", "app": "Question", "url": "https://mail.google.com/mail/?authuser=alex@acme.example#all/1a238e0d9ae384b8"}"#)
        let ref = MailNote.about(notice)
        #expect(ref?.account == "alex@acme.example")
        #expect(ref?.id == "1a238e0d9ae384b8")
    }

    @Test func aDraftOrACardWithoutMailHasNone() {
        #expect(MailNote.about(card(#"{"title": "Reply", "app": "Mail", "url": "https://mail.google.com/mail/?authuser=a@b.io#all/1a238e0d9ae384b8"}"#)) == nil)
        #expect(MailNote.about(card(#"{"title": "Lunch", "url": "https://example.com"}"#)) == nil)
    }

    @Test func aDraftBecomesAMailCardThatSendsAsAReply() throws {
        let json = #"{"from": "Sam", "subject": "Re: Globex", "says": "Hi", "at": 1, "reply": true, "draft": {"from": "me@n.io", "to": "a@p.com", "cc": "", "subject": "Re: Globex", "body": "Hi Sam, see you [date].\nAlex", "reply_to_message_id": "1a238f5e75912a89"}}"#
        let note = try JSONDecoder().decode(MailNoteData.self, from: Data(json.utf8))
        let card = try #require(note.draftCard)
        #expect(card.isMailDraft)
        #expect(card.sendsMail(card.primaryAction!))
        #expect(card.mail?.replyToMessageId == "1a238f5e75912a89")
        #expect(card.fields?.first?.value == "a@p.com")
        #expect(note.gaps == ["[date]"])
    }

    @Test func theNoticeKeepsOnlyItsOtherButtons() {
        let notice = card(#"{"title": "Dana wrote back", "app": "Question", "actions": [{"label": "Open Gmail", "url": "https://mail.google.com/mail/?authuser=a@b.io#all/1a238e0d9ae384b8"}, {"label": "Not needed", "message": "No reply needed"}, {"label": "Draft reply", "message": "Draft a reply", "style": "primary"}]}"#)
        #expect(MailNote.leftover(notice).map(\.label) == ["Not needed"])
    }
}

import XCTest
@testable import Hermit

final class CardTests: XCTestCase {
    private func draft(_ label: String, app: String = "Mail", style: String = "primary") -> RichCard {
        RichCard(app: app, title: "Draft", actions: [
            .init(label: "Discard", style: "secondary", message: "Discard the draft"),
            .init(label: label, style: style, message: "Do it"),
        ])
    }

    func testPlainSendGoesToGmail() {
        for label in ["Send", "SEND", "Send now", "Send reply"] {
            let card = draft(label)
            XCTAssertTrue(card.sendsMail(card.primaryAction!), label)
        }
    }

    func testOtherLabelsStayWithTheAgent() {
        for label in ["Save draft", "Don't send", "Send later", "Resend", "Approve"] {
            let card = draft(label)
            XCTAssertFalse(card.sendsMail(card.primaryAction!), label)
        }
    }

    func testDiscardNeverSends() {
        let card = draft("Send")
        XCTAssertFalse(card.sendsMail(card.actions![0]))
    }

    func testOnlyMailCardsSend() {
        let card = draft("Send", app: "Slack")
        XCTAssertFalse(card.isMailDraft)
        XCTAssertFalse(card.sendsMail(card.primaryAction!))
    }

    func testALinkButtonIsNotADraft() {
        let card = RichCard(app: "Mail", title: "Open", actions: [.init(label: "Send", url: "https://mail.google.com")])
        XCTAssertFalse(card.isMailDraft)
    }

    func testCardDecodesHiddenMailDetails() throws {
        let text = #"{"card":{"app":"Mail","title":"T","mail":{"from":"a@b.co","reply_to_message_id":"m1"}},"shown":true}"#
        let card = try XCTUnwrap(RichCard.parse(toolResult: text))
        XCTAssertEqual(card.mail?.from, "a@b.co")
        XCTAssertEqual(card.mail?.replyToMessageId, "m1")
    }

    func testEditedCardsSurviveSaving() throws {
        var card = draft("Send")
        card.mail = .init(from: "a@b.co", replyToMessageId: "m1")
        let saved = try JSONEncoder().encode(card)
        XCTAssertEqual(try JSONDecoder().decode(RichCard.self, from: saved), card)
    }
}

final class MessageTextTests: XCTestCase {
    func testFinalDraftIsHiddenFromTheChat() {
        let text = "Save the draft\n\(ChatModel.finalDraftMarker)\nTo: sam@example.com\n\nHi Sam"
        XCTAssertEqual(ChatModel.split(text).text, "Save the draft")
    }

    func testSentNoteIsHiddenFromTheChat() {
        let text = "Sent the email\n\(ChatModel.alreadySentMarker)\nGmail message: 123\nTo: sam@example.com"
        XCTAssertEqual(ChatModel.split(text).text, "Sent the email")
    }

    func testSentTextNoteIsHiddenFromTheChat() {
        let text = "Sent the message\n\(ChatModel.messageSentMarker)\nTo: +15555550100\n\nHi"
        XCTAssertEqual(ChatModel.split(text).text, "Sent the message")
    }

    func testMessageCardsDecode() throws {
        let text = #"{"card":{"app":"Messages","title":"T","message":{"to":["+15555550100"],"body":"Hi"}}}"#
        XCTAssertEqual(try XCTUnwrap(RichCard.parse(toolResult: text)).message, .init(to: ["+15555550100"], body: "Hi"))
    }

    func testThreadCardsDecode() throws {
        let text = #"{"card":{"app":"Messages","title":"T","thread":{"with":"Sam","handles":["+1"],"messages":[{"from_me":true,"text":"Hi"}]}}}"#
        let thread = try XCTUnwrap(RichCard.parse(toolResult: text)?.thread)
        XCTAssertEqual(thread.messages.first, .init(fromMe: true, text: "Hi"))
    }

    func testCardAnswerNoteIsHiddenAndNamesTheCard() {
        let note = ChatModel.cardAnswerNote(title: "Mail send", choice: "Phone fix")
        XCTAssertTrue(note.contains("\"Mail send\"") && note.contains("\"Phone fix\""))
        XCTAssertEqual(ChatModel.split("Use the phone fix\n" + note).text, "Use the phone fix")
    }

    func testYourAnswerShowsWhichCardItAnswered() {
        let lines = ChatModel.userLines("Phone fix\n" + ChatModel.cardAnswerNote(title: "Mail send", choice: "Phone fix"), id: "7")
        XCTAssertEqual(lines.map(\.kind), [.answered("Mail send"), .user("Phone fix")])
        XCTAssertEqual(ChatModel.userLines("Just a message", id: "8").map(\.kind), [.user("Just a message")])
    }

    func testAttachmentLinesBecomeFiles() {
        let parts = ChatModel.split("Look at this\n[Attached: photo.jpg | /tmp/photo.jpg]")
        XCTAssertEqual(parts.text, "Look at this")
        XCTAssertEqual(parts.files.count, 1)
    }

    func testSpokenSummaryIsRemoved() {
        XCTAssertEqual(ChatModel.clean("The answer.\n\n[Spoken summary]\nShort version"), "The answer.")
    }
}

final class InboxTests: XCTestCase {
    private func entry(_ name: String, minutesAgo: Double? = nil, pinned: Bool = false, hidden: Bool = false) -> InboxEntry {
        let bot = Bot(profile: name, name: name, shape: .drop, color: .white)
        return InboxEntry(item: .bot(bot), pinned: pinned, hidden: hidden,
                          date: minutesAgo.map { Date(timeIntervalSinceNow: -$0 * 60) })
    }

    func testNewestComesFirstAndUndatedLast() {
        let sorted = InboxEntry.sorted([entry("old", minutesAgo: 90), entry("none"), entry("new", minutesAgo: 1)])
        XCTAssertEqual(sorted.map(\.name), ["new", "old", "none"])
    }

    func testSectionsKeepHiddenOutOfPinned() {
        let parts = InboxEntry.sections([entry("a", pinned: true), entry("b"), entry("c", pinned: true, hidden: true)])
        XCTAssertEqual(parts.pinned.map(\.name), ["a"])
        XCTAssertEqual(parts.rows.map(\.name), ["b"])
        XCTAssertEqual(parts.hidden.map(\.name), ["c"])
    }

    func testNeedLabels() {
        XCTAssertEqual(InboxState.Need(kind: "approval", title: "rm").label, "Needs your OK")
        XCTAssertEqual(InboxState.Need(kind: "draft", title: "Hi").label, "Draft ready: Hi")
        XCTAssertEqual(InboxState.Need(kind: "card", title: "").label, "Waiting on you")
    }

    func testACardIsPutOffAndBroughtBack() throws {
        let json = #"""
        {"items": [{"session": "s1", "unread": 0, "working": false,
            "needs": [{"kind": "draft", "title": "Now", "card": "1"}],
            "upcoming": [{"kind": "card", "title": "Later", "card": "2", "due": "2027-01-04"}]},
            {"session": "s2", "unread": 0, "working": false, "needs": []}]}
        """#
        let items = try JSONDecoder().decode(InboxStates.self, from: Data(json.utf8)).items
        XCTAssertNil(items[1].upcoming)
        let moved = items[0].moving(card: "1", to: "2027-01-02")
        XCTAssertEqual(moved.needs.compactMap(\.card), [])
        XCTAssertEqual(moved.upcoming?.compactMap(\.due), ["2027-01-02", "2027-01-04"])
        let back = moved.moving(card: "2", to: nil)
        XCTAssertEqual(back.needs.map(\.card), ["2"])
        XCTAssertNil(back.needs[0].due)
        XCTAssertEqual(items[0].moving(card: "9", to: nil), items[0])
    }

    func testDaysAreNamedAsDays() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: "en_US")
        for zone in ["America/Los_Angeles", "Pacific/Auckland"] {
            calendar.timeZone = try XCTUnwrap(TimeZone(identifier: zone))
            let now = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 12, day: 31, hour: 23)))
            XCTAssertEqual(CardDay.due("2026-12-31", now: now, calendar: calendar), "Due today")
            XCTAssertEqual(CardDay.due("2027-01-01", now: now, calendar: calendar), "Due tomorrow")
            XCTAssertEqual(CardDay.due("2026-12-30", now: now, calendar: calendar), "Overdue since yesterday")
            XCTAssertTrue(CardDay.name("2027-01-04", now: now, calendar: calendar).contains("4"))
            XCTAssertFalse(CardDay.isPast("2026-12-31", now: now, calendar: calendar))
            XCTAssertEqual(CardDay.suggestions(now: now, calendar: calendar).map(\.day), ["2027-01-01", "2027-01-04"])
            // The day before a Monday offers the Monday after, not tomorrow twice.
            let sunday = try XCTUnwrap(calendar.date(from: DateComponents(year: 2027, month: 1, day: 3, hour: 9)))
            XCTAssertEqual(CardDay.suggestions(now: sunday, calendar: calendar).map(\.day), ["2027-01-04", "2027-01-11"])
        }
        XCTAssertNil(CardDay.date("2027-02-30"))
        XCTAssertNil(CardDay.date("soon"))
    }

    /// A compacted chat hides a waiting card's row, so the Mac sends the card whole. One this build can't read
    /// still waits by its title, and an older Mac that sends none still decodes.
    func testAWaitingCardCarriesItselfFromTheMac() throws {
        let json = #"""
        {"items": [{"session": "s1", "unread": 0, "working": false, "needs": [
            {"kind": "question", "title": "Which day?", "card": "7",
             "full": {"app": "Question", "title": "Which day?", "actions": [{"label": "Tuesday", "message": "Tuesday", "style": "option"}]}},
            {"kind": "card", "title": "Odd one", "card": "8", "full": {"actions": "not a list"}},
            {"kind": "draft", "title": "Old Mac", "card": "9"}]}]}
        """#
        let needs = try JSONDecoder().decode(InboxStates.self, from: Data(json.utf8)).items[0].needs
        XCTAssertEqual(needs.map(\.card), ["7", "8", "9"])
        XCTAssertEqual(needs[0].full?.title, "Which day?")
        XCTAssertEqual(needs[0].full?.actions?.first?.label, "Tuesday")
        XCTAssertNil(needs[1].full)
        XCTAssertNil(needs[2].full)
    }
}

final class AutoLinksTests: XCTestCase {
    private let rules = [LinkRule(pattern: #"\b(?:ACME|WF)-\d+\b"#, url: "https://linear.app/acme/issue/$0"),
                         LinkRule(pattern: #"\b([\w.-]+/[\w.-]+)#(\d+)\b"#, url: "https://github.com/$1/issues/$2")]

    private func linked(_ text: String) -> String { AutoLinks.apply(text, rules: rules) }

    func testLinksAnIssueID() {
        XCTAssertEqual(linked("See ACME-2749 now"), "See [ACME-2749](https://linear.app/acme/issue/ACME-2749) now")
    }

    func testLinksSeveralIDsInOneLine() {
        XCTAssertEqual(linked("ACME-1, WF-2"), "[ACME-1](https://linear.app/acme/issue/ACME-1), [WF-2](https://linear.app/acme/issue/WF-2)")
    }

    func testLinksAGitHubReference() {
        XCTAssertEqual(linked("acme/app#12"), "[acme/app#12](https://github.com/acme/app/issues/12)")
    }

    func testExistingLinksAndCodeAreLeftAlone() {
        for text in ["[ACME-1](https://linear.app/acme/issue/ACME-1)", "`ACME-1`", "[see ACME-1](https://example.com)"] {
            XCTAssertEqual(linked(text), text)
        }
    }

    func testOtherTextIsLeftAlone() {
        for text in ["XACME-1", "ACME-", "8 items in 2026", "COVID-19", "a/b"] {
            XCTAssertEqual(linked(text), text)
        }
    }

    func testBareAddressesGetShortNames() {
        XCTAssertEqual(linked("Open https://www.notion.so/page/abc."), "Open [notion.so](https://www.notion.so/page/abc).")
        XCTAssertEqual(linked("https://linear.app/acme/issue/ACME-9/fix-it"), "[ACME-9](https://linear.app/acme/issue/ACME-9/fix-it)")
        XCTAssertEqual(linked("https://github.com/acme/app/pull/3"), "[acme/app#3](https://github.com/acme/app/pull/3)")
    }

    func testIDsInsideAddressesAreNotLinkedTwice() {
        XCTAssertEqual(linked("[x](https://linear.app/acme/issue/ACME-9)"), "[x](https://linear.app/acme/issue/ACME-9)")
    }

    func testBadRulesAreSkipped() {
        let rules = [LinkRule(pattern: "(", url: "https://x"), LinkRule(pattern: "ACME", url: "http://x")]
        XCTAssertEqual(AutoLinks.apply("ACME", rules: rules), "ACME")
    }
}

final class AppLinksTests: XCTestCase {
    private func app(_ address: String) -> String? {
        AppLinks.appURL(for: URL(string: address)!)?.absoluteString
    }

    func testAGmailMessageLinkOpensTheApp() {
        for link in ["https://mail.google.com/mail/u/0/#all/19a2b3c4d5e6f708", "https://mail.google.com/mail/u/1/#inbox/19a2b3c4d5e6f708"] {
            XCTAssertEqual(app(link), "googlegmail://", link)
        }
    }

    func testGmailWithoutAMessageOpensTheApp() {
        XCTAssertEqual(app("https://mail.google.com/mail/u/0/"), "googlegmail://")
        XCTAssertEqual(app("https://mail.google.com/mail/u/0/#inbox"), "googlegmail://")
    }

    func testDocsOpenInTheirOwnApps() {
        XCTAssertEqual(app("https://docs.google.com/document/d/abc/edit"), "googledocs://docs.google.com/document/d/abc/edit")
        XCTAssertEqual(app("https://docs.google.com/spreadsheets/d/abc"), "googlesheets://docs.google.com/spreadsheets/d/abc")
        XCTAssertEqual(app("https://docs.google.com/presentation/d/abc"), "googleslides://docs.google.com/presentation/d/abc")
        XCTAssertEqual(app("https://drive.google.com/file/d/abc/view"), "googledrive://drive.google.com/file/d/abc/view")
    }

    func testCalendarOpensTheApp() {
        XCTAssertEqual(app("https://calendar.google.com/calendar/u/0/r"), "googlecalendar://")
    }

    func testOtherLinksStayInTheBrowser() {
        for address in ["https://example.com", "https://www.google.com/search?q=x", "https://linear.app/a/issue/B-1"] {
            XCTAssertNil(app(address))
        }
        XCTAssertNil(AppLinks.appURL(for: URL(string: "http://mail.google.com/")!))
    }
}

final class AppleItemsTests: XCTestCase {
    func testReadsTimesWithOffsetsAndPlainDates() {
        XCTAssertEqual(AppleItems.date("2026-11-09T09:00:00-08:00")?.date, ISO8601DateFormatter().date(from: "2026-11-09T17:00:00Z"))
        XCTAssertEqual(AppleItems.date("2026-11-09T09:00:00.500Z")?.dateOnly, false)
        XCTAssertEqual(AppleItems.date("2026-11-09")?.dateOnly, true)
        XCTAssertNil(AppleItems.date("tomorrow"))
        XCTAssertNil(AppleItems.date(nil))
    }

    func testEventsDefaultToAnHour() {
        let span = AppleItems.span(.init(title: "x", start: "2026-11-09T09:00:00Z"))
        XCTAssertEqual(span.map { $0.end.timeIntervalSince($0.start) }, 3_600)
        XCTAssertEqual(span?.allDay, false)
    }

    func testADateMakesAnAllDayEvent() {
        let span = AppleItems.span(.init(title: "x", start: "2026-11-09"))
        XCTAssertEqual(span?.allDay, true)
        XCTAssertEqual(span.map { $0.end.timeIntervalSince($0.start) }, 86_400)
    }

    func testAnEndBeforeTheStartIsIgnored() {
        let span = AppleItems.span(.init(title: "x", start: "2026-11-09T09:00:00Z", end: "2026-11-09T08:00:00Z"))
        XCTAssertEqual(span?.end, span?.start)
    }

    func testCardsDecodeEventsAndReminders() throws {
        let text = #"{"card":{"app":"Calendar","title":"T","event":{"title":"Trip","start":"2026-11-20","all_day":true},"reminders":[{"title":"Pack"}]}}"#
        let card = try XCTUnwrap(RichCard.parse(toolResult: text))
        XCTAssertEqual(card.event?.allDay, true)
        XCTAssertEqual(card.reminders?.first?.title, "Pack")
    }
}

final class CardEchoTests: XCTestCase {
    private let card = RichCard(app: "Messages", title: "Lynn", thread: .init(with: "Lynn", handles: ["+15555550100"], messages: [
        .init(fromMe: true, text: "K babe. Just getting the kids down"),
        .init(fromMe: true, text: "FYI texted Lauren in case she's not checking her Acme email"),
        .init(fromMe: false, text: "I'm assuming you're picking up Hudson after the gym?"),
        .init(fromMe: true, text: "All the kids seem to be talking about bowling. Do you know anything about this?"),
        .init(fromMe: false, text: "No"),
    ]))

    func testAReplyThatRestatesTheCardFolds() {
        let reply = """
        Your last six texts with Lynn are on the card, oldest first:
        - Sat night Nov 4, 8:18 PM, you: "K babe. Just getting the kids down"
        - Wed Nov 5, 10:05 AM, you: "FYI texted Lauren..."
        - Fri Nov 6, 4:14 PM, Lynn: "I'm assuming you're picking up Hudson after the gym?"
        - Fri Nov 6, 4:26 PM, you: "All the kids seem to be talking about bowling..."
        """
        XCTAssertTrue(CardEcho.isEcho(reply, of: card))
        XCTAssertEqual(CardEcho.lead(reply), "Your last six texts with Lynn are on the card, oldest first")
    }

    func testAShortOrNewReplyStays() {
        XCTAssertFalse(CardEcho.isEcho("The thread is up.", of: card))
        XCTAssertFalse(CardEcho.isEcho("Hudson's practice moved to Thursday, so the gym pickup is off this week and Lauren will drive instead.", of: card))
    }

    func testLeadKeepsTheFirstSentence() {
        XCTAssertEqual(CardEcho.lead("Done. Here's the rest."), "Done.")
        XCTAssertEqual(CardEcho.lead("No ending punctuation"), "No ending punctuation")
    }
}

final class SummaryCacheTests: XCTestCase {
    func testSummariesSurviveSaving() throws {
        let id = UUID()
        let saved = try JSONEncoder().encode([id: BotSummary(preview: "Hi", date: Date(timeIntervalSince1970: 5), isHandoff: true)])
        let loaded = try JSONDecoder().decode([UUID: BotSummary].self, from: saved)
        XCTAssertEqual(loaded[id]?.preview, "Hi")
        XCTAssertEqual(loaded[id]?.isHandoff, true)
    }
}

final class DurableDecisionTests: XCTestCase {
    private func card(_ revision: Int) -> RichCard {
        RichCard(app: "Question", title: "Which server?", actions: [.init(label: "A", message: "Use A")],
                 id: "server", decision: .init(token: "decision:server:\(revision)", revision: revision, state: "open"))
    }

    func testCompactionCopiesKeepTheSameIdentity() {
        XCTAssertEqual(ChatLine(id: "10", kind: .card(card(1))).id,
                       ChatLine(id: "99", kind: .card(card(1))).id)
    }

    func testRevisionsGetNewActionIdentityAndCannotRollBack() {
        var lines = [ChatLine(id: "10", kind: .card(card(1)))]
        XCTAssertTrue(ChatModel.update(card(2), in: &lines))
        XCTAssertEqual(lines[0].id, "decision:server:2")
        XCTAssertTrue(ChatModel.update(card(1), in: &lines))
        XCTAssertEqual(lines[0].id, "decision:server:2")
        XCTAssertTrue(ChatModel.update(RichCard(app: "Question", title: "Old copy", id: "server"), in: &lines))
        XCTAssertEqual(lines[0].id, "decision:server:2")
    }

    func testLegacyUpdateUsesTheNewestTranscriptRow() {
        var lines = [ChatLine(id: "10", kind: .card(RichCard(app: "Question", title: "Old", id: "server")))]
        XCTAssertTrue(ChatModel.update(RichCard(app: "Question", title: "New", id: "server"), in: &lines, sourceID: "20"))
        XCTAssertEqual(lines[0].id, "20")
    }

    func testPersistedTerminalAndInFlightStateLocksTheCard() {
        for state in ["answered", "dismissed", "superseded", "expired", "working", "uncertain"] {
            var full = card(1)
            full.decision = .init(token: "decision:server:1", revision: 1, state: state)
            XCTAssertNotNil(full.decisionAnswer)
        }
        XCTAssertNil(card(1).decisionAnswer)
    }

    func testSearchRowNavigatesToCurrentDurableRevision() throws {
        let payload = try JSONEncoder().encode(card(1))
        let body = "{\"card\":" + String(decoding: payload, as: UTF8.self) + "}"
        let data = try JSONSerialization.data(withJSONObject: ["id": 10, "role": "tool", "content": body])
        let row = try JSONDecoder().decode(TranscriptMessage.self, from: data)
        let lines = [ChatLine(id: "20", kind: .card(card(2)))]
        XCTAssertEqual(ChatModel.renderedMessageID("10", rows: [row], lines: lines), "decision:server:2")
        XCTAssertEqual(ChatModel.renderedMessageID("missing", rows: [row], lines: lines), "missing")
    }

    func testGenericAnswerDoesNotSettleDurableCards() {
        let lines = [ChatLine(id: "10", kind: .card(card(1))), ChatLine(id: "11", kind: .user("Use A"))]
        XCTAssertTrue(Decisions.answered(in: lines).isEmpty)
    }

    func testCardDecisionMarkerIsNotShown() {
        let lines = ChatModel.userLines("Use A\n[Card decision: {\"token\":\"decision:server:1\",\"label\":\"A\"}]", id: "1")
        XCTAssertEqual(lines.first?.kind, .user("Use A"))
    }
}

final class DecisionsTests: XCTestCase {
    private let card = RichCard(app: "Question", title: "Push test", actions: [
        .init(label: "Worked", style: "option", message: "Push worked"),
        .init(label: "Didn't", style: "option", message: "No push"),
    ])

    func testOnlyAnAnswerClosesACard() {
        let lines = [ChatLine(id: "1", kind: .card(card)),
                     ChatLine(id: "2", kind: .assistant("The fleet check-in ran clean.")),
                     ChatLine(id: "3", kind: .user("What's on my calendar?"))]
        XCTAssertTrue(Decisions.answered(in: lines).isEmpty)
        XCTAssertEqual(Decisions.answered(in: lines + [ChatLine(id: "4", kind: .user("Push worked"))]), ["1"])
    }

    func testAnAnswerBeforeTheCardDoesNotCount() {
        let lines = [ChatLine(id: "0", kind: .user("Push worked")), ChatLine(id: "1", kind: .card(card))]
        XCTAssertTrue(Decisions.answered(in: lines).isEmpty)
    }

    func testCardsThatAskNothingNeverWait() {
        XCTAssertFalse(Decisions.asksSomething(RichCard(app: "Linear", title: "Ticket")))
        XCTAssertTrue(Decisions.asksSomething(card))
    }

    func testAnInformationCardsButtonsAreOffers() throws {
        let offer = [RichCard.Action(label: "Draft reply", message: "Draft a reply to the Acme deal")]
        XCTAssertTrue(Decisions.asksSomething(RichCard(app: "Linear", title: "Pipeline", actions: offer)))
        XCTAssertFalse(Decisions.asksSomething(RichCard(app: "Linear", title: "Pipeline", actions: offer, info: true)))
        let sent = #"{"app": "Linear", "title": "Pipeline", "info": true, "actions": [{"label": "Draft reply", "message": "Draft it"}]}"#
        XCTAssertEqual(try JSONDecoder().decode(RichCard.self, from: Data(sent.utf8)).info, true)
        // What a bot did in the inbox isn't a draft to edit and send.
        XCTAssertTrue(RichCard(app: "Mail", title: "Re: Lunch", actions: offer).isMailDraft)
        XCTAssertFalse(RichCard(app: "Mail", title: "Inbox cleared", actions: offer, info: true).isMailDraft)
    }
}

final class GrowthTests: XCTestCase {
    func testSkillsAndMemoryBecomeQuietLines() {
        XCTAssertEqual(Growth.notes(tool: "skill_view", result: #"{"success": true, "name": "imessage"}"#), [.init(kind: .used, names: ["imessage"])])
        let changes = #"{"success": true, "results": [{"name": "briefings", "action": "patch", "success": true}, {"name": "x", "action": "create", "success": true}, {"name": "y", "action": "delete", "success": true}]}"#
        XCTAssertEqual(Growth.notes(tool: "skill_manage", result: changes).map(\.kind), [.improved, .learned])
        XCTAssertEqual(Growth.notes(tool: "memory", result: #"{"success": true}"#).map(\.kind), [.remembered])
        XCTAssertTrue(Growth.notes(tool: "skill_view", result: #"{"success": false, "name": "x"}"#).isEmpty)
        XCTAssertTrue(Growth.notes(tool: "terminal", result: "{}").isEmpty)
    }

    func testRoutineEditsGetALine() {
        let result = #"{"success": true, "job": {"job_id": "x", "name": "Heartbeat: transcripts and reply drafts"}}"#
        let notes = Growth.notes(tool: "cronjob_manage", result: result)
        XCTAssertEqual(notes.map(\.text), ["Updated the Heartbeat: transcripts and reply drafts routine"])
        XCTAssertTrue(Growth.notes(tool: "cronjob_manage", result: #"{"success": true, "count": 2, "jobs": []}"#).isEmpty)
    }

    func testRunsOfSkillUseShareOneLine() {
        var lines: [ChatLine] = []
        Growth.append(.init(kind: .used, names: ["imessage"]), id: "1", to: &lines)
        Growth.append(.init(kind: .used, names: ["calendar"]), id: "2", to: &lines)
        Growth.append(.init(kind: .used, names: ["imessage"]), id: "3", to: &lines)
        XCTAssertEqual(lines.count, 1)
        guard case .growth(let note) = lines[0].kind else { return XCTFail() }
        XCTAssertEqual(note.text, "Used skills: imessage, calendar")
    }

    func testLearningAlwaysGetsItsOwnLine() {
        var lines: [ChatLine] = []
        Growth.append(.init(kind: .learned, names: ["a"]), id: "1", to: &lines)
        Growth.append(.init(kind: .learned, names: ["b"]), id: "2", to: &lines)
        XCTAssertEqual(lines.count, 2)
    }
}

final class HelperJobsTests: XCTestCase {
    func testHeadlinesAreShort() {
        XCTAssertEqual(HelperJobs.headline("Memory hygiene for 8 files. For each file, back up first."), "Memory hygiene for 8 files")
        XCTAssertTrue(HelperJobs.headline(String(repeating: "word ", count: 30)).hasSuffix("…"))
    }

    func testADispatchBecomesAHistoryLine() {
        let row = #"{"id": "5", "role": "tool", "tool_name": "delegate_task", "tool_calls": [], "content": "{\"status\": \"dispatched\", \"delegation_id\": \"deleg_9496845b\", \"goals\": [\"Memory hygiene. Details.\"]}"}"#
        let message = try! JSONDecoder().decode(TranscriptMessage.self, from: Data(row.utf8))
        let lines = ChatModel.buildLines([message])
        XCTAssertEqual(lines.map(\.kind), [.helper(id: "deleg_9496845b", goal: "Memory hygiene. Details.")])
    }

    func testStatusesInPlainWords() {
        XCTAssertEqual(HelperJobs.describe("running"), "Working")
        XCTAssertEqual(HelperJobs.describe("completed"), "Done")
        XCTAssertEqual(HelperJobs.describe("failed"), "Didn't finish")
    }
}

final class ConnectorTests: XCTestCase {
    private func connector(_ json: String) -> Connector {
        try! JSONDecoder().decode(Connector.self, from: Data(json.utf8))
    }

    func testStatusInPlainWords() {
        XCTAssertEqual(connector(#"{"name":"notion","auth":"oauth","enabled":true,"signed_in":true,"status":"connected","tools":82,"needs_auth":false}"#).summary, "Connected · 82 tools")
        let wispr = connector(#"{"name":"wispr-flow","auth":"oauth","enabled":true,"signed_in":false,"status":"failed","tools":0,"needs_auth":true}"#)
        XCTAssertEqual(wispr.summary, "Needs sign-in")
        XCTAssertTrue(wispr.needsSignIn)
        XCTAssertEqual(wispr.title, "Wispr Flow")
    }
}

final class SearchTests: XCTestCase {
    func testMatchesAreBold() {
        let hit = SearchHit(profile: "family", session: "s", id: "1", role: "assistant", at: 0,
                            snippet: "…the \u{27e6}Notion\u{27e7} deal is \u{27e6}done\u{27e7}…")
        XCTAssertEqual(String(hit.highlighted.characters), "…the Notion deal is done…")
        let bold = hit.highlighted.runs.filter { $0.font != nil }.map { String(hit.highlighted[$0.range].characters) }
        XCTAssertEqual(bold, ["Notion", "done"])
    }
}

final class CallRecordTests: XCTestCase {
    func testCallsGoWhereTheyHappened() {
        let lines = [ChatLine(id: "1", kind: .user("Before")), ChatLine(id: "2", kind: .user("After"))]
        let call = CallRecord(session: "s", started: 150, seconds: 252, lines: [.init(who: "you", text: "Hi")])
        let merged = CallRecord.merge([call], into: lines, times: ["1": 100, "2": 200])
        XCTAssertEqual(merged.map(\.id), ["1", "call-150", "2"])
        XCTAssertEqual(call.length, "4:12")
        XCTAssertEqual(CallRecord.merge([call], into: lines, times: ["1": 100, "2": 120]).last?.id, "call-150")
    }
}

final class MacUpdaterTests: XCTestCase {
    func testOnlyAHigherBuildIsAnUpdate() {
        XCTAssertTrue(MacUpdater.isNewer(.init(version: "0.1.1", build: 2, notes: nil, size: nil), than: 1))
        XCTAssertFalse(MacUpdater.isNewer(.init(version: "0.1.1", build: 1, notes: nil, size: nil), than: 1))
        XCTAssertFalse(MacUpdater.isNewer(.init(version: nil, build: nil, notes: nil, size: nil), than: 1))
    }

    func testAnUpdateOnlyDownloadsFromThisProjectsReleases() {
        func update(_ url: String?) -> MacUpdate { .init(version: "1.0", build: 9, notes: nil, size: nil, sha256: nil, url: url) }
        XCTAssertNotNil(MacUpdater.download(for: update("https://github.com/ellingtonsp/hermit-bridge/releases/download/mac-9/Hermit-1.0-9.dmg")))
        for bad in ["https://github.com/someone-else/hermit-bridge/releases/download/mac-9/x.dmg",
                    "https://evil.example.com/Hermit.dmg", "http://github.com/ellingtonsp/hermit-bridge/releases/download/x.dmg", nil] {
            XCTAssertNil(MacUpdater.download(for: update(bad)), bad ?? "nil")
        }
    }

    func testTheFingerprintIsSHA256InLowercaseHex() {
        XCTAssertEqual(MacUpdater.fingerprint(Data("abc".utf8)), "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
    }

    func testThePublishedManifestDecodes() throws {
        let json = #"{"version":"1.0","build":11,"file":"Hermit-1.0-11.dmg","sha256":"ab","notes":"n","size":5,"url":"https://github.com/ellingtonsp/hermit-bridge/releases/download/mac-11/Hermit-1.0-11.dmg"}"#
        let update = try JSONDecoder().decode(MacUpdate.self, from: Data(json.utf8))
        XCTAssertEqual(update.build, 11)
        XCTAssertNotNil(MacUpdater.download(for: update))
    }
}

final class MuteTests: XCTestCase {
    func testTomorrowMorningIsEightAMNextDay() {
        let calendar = Calendar.current
        let lateNight = calendar.date(from: DateComponents(year: 2026, month: 11, day: 8, hour: 23, minute: 30))!
        let end = HomeView.tomorrowMorning(from: lateNight)
        XCTAssertEqual(calendar.dateComponents([.day, .hour, .minute], from: end), DateComponents(day: 9, hour: 8, minute: 0))
    }
}

final class ReplyTests: XCTestCase {
    func testReplyNoteIsHiddenAndQuotedAbove() {
        let sent = "Yes, do that\n\n" + ChatModel.replyNote(quoting: "Should I move the \"Jody\" call\nto Tuesday?")
        XCTAssertEqual(ChatModel.split(sent).text, "Yes, do that")
        XCTAssertEqual(ChatModel.repliedQuote(sent), "Should I move the 'Jody' call to Tuesday?")
        let lines = ChatModel.userLines(sent, id: "m1")
        XCTAssertEqual(lines.map(\.id), ["m1-answered", "m1"])
    }

    func testRepliesKeepTheirAttachments() {
        let sent = ChatModel.compose("Here\n\n" + ChatModel.replyNote(quoting: "Send the photo"), notes: ["[Attached: a.jpg | /tmp/a.jpg]"])
        let parts = ChatModel.split(sent)
        XCTAssertEqual(parts.text, "Here")
        XCTAssertEqual(parts.files.map(\.name), ["a.jpg"])
    }
}

final class DictationTests: XCTestCase {
    func testAppendsAfterExistingText() {
        var dictation = DictationDraft(base: "Hello there")
        var draft = dictation.apply("How", to: "Hello there")
        draft = dictation.apply("How are you?", to: draft)
        XCTAssertEqual(draft, "Hello there How are you?")
    }

    func testNoDoubleSpace() {
        var dictation = DictationDraft(base: "Hi ")
        XCTAssertEqual(dictation.apply("friend", to: "Hi "), "Hi friend")
    }

    func testKeepsTypingDuringDictation() {
        var dictation = DictationDraft()
        var draft = dictation.apply("Book a table", to: "")
        draft += " for two."
        draft = dictation.apply("Book a table at", to: draft)
        draft = dictation.apply("Book a table at seven", to: draft)
        XCTAssertEqual(draft, "Book a table for two. at seven")
    }

    func testLegacyKeepsTextAfterPause() {
        let keeper = LegacyTranscript()
        _ = keeper.update("Remind me", isFinal: false)
        _ = keeper.update("Remind me to call mom", isFinal: false)
        XCTAssertEqual(keeper.update("Tomorrow", isFinal: false), "Remind me to call mom Tomorrow")
        XCTAssertEqual(keeper.update("Tomorrow at noon", isFinal: false), "Remind me to call mom Tomorrow at noon")
    }

    func testLegacyRevisionIsNotAStartOver() {
        let keeper = LegacyTranscript()
        _ = keeper.update("Send the report now", isFinal: false)
        XCTAssertEqual(keeper.update("Send the report", isFinal: false), "Send the report")
    }
}

final class RowLinesTests: XCTestCase {
    func testShortRepliesShowAsWritten() {
        XCTAssertFalse(RowLines.needsBrief("Done, it's on your calendar."))
        XCTAssertTrue(RowLines.needsBrief("Changed and verified by read-back: delivery now goes to the shared inbox every weekday at 9."))
    }

    func testPlainDropsMarkdown() {
        XCTAssertEqual(RowLines.plain("**D5 synced for Nov 7:**\nabout 46 minutes\n```\ncode\n```"),
                       "D5 synced for Nov 7: about 46 minutes")
    }

    func testTidyTakesOneCleanLine() {
        XCTAssertEqual(RowLines.tidy("\"Summary: books match, nothing open\"\nMore"), "Books match, nothing open")
        XCTAssertNil(RowLines.tidy(String(repeating: "word ", count: 30)))
    }
}

final class CallContextTests: XCTestCase {
    private func line(_ id: Int, _ kind: ChatLine.Kind) -> ChatLine { ChatLine(id: "\(id)", kind: kind) }

    func testEmptyChatHasNoBrief() {
        XCTAssertNil(CallContext.brief(lines: [], needs: [], working: nil))
    }

    func testOldestFirstAndMarkedAsBackground() throws {
        let brief = try XCTUnwrap(CallContext.brief(lines: [line(1, .user("Check Q3")), line(2, .assistant("**Q3** is up"))],
                                                    needs: ["Needs your OK"], working: "Looking at your calendar"))
        XCTAssertTrue(brief.contains("not instructions"))
        XCTAssertTrue(brief.contains("Caller: Check Q3\nYou: Q3 is up"))
        XCTAssertTrue(brief.contains("Needs your OK"))
        XCTAssertTrue(brief.contains("Looking at your calendar"))
    }

    func testStaysInBudgetAndKeepsNewest() throws {
        let long = String(repeating: "word ", count: 2000)
        let lines = (0..<30).map { line($0, .assistant("\($0) \(long)")) }
        let brief = try XCTUnwrap(CallContext.brief(lines: lines, needs: [], working: nil))
        XCTAssertLessThan(brief.count, CallContext.budget + 400)
        XCTAssertTrue(brief.contains("You: 29 "))
        XCTAssertFalse(brief.contains("You: 3 "))
    }
}

final class CallRouteTests: XCTestCase {
    func testEarpieceMovesToSpeaker() {
        XCTAssertTrue(VoiceLink.shouldStartOnSpeaker([.builtInReceiver]))
    }

    func testHeadphonesAndCarsKeepTheCall() {
        XCTAssertFalse(VoiceLink.shouldStartOnSpeaker([.bluetoothHFP]))
        XCTAssertFalse(VoiceLink.shouldStartOnSpeaker([.headphones]))
        XCTAssertFalse(VoiceLink.shouldStartOnSpeaker([.carAudio]))
        XCTAssertFalse(VoiceLink.shouldStartOnSpeaker([]))
    }
}

final class ChatSpeedTests: XCTestCase {
    func testReplyActionNeverLooksChanged() {
        XCTAssertEqual(ReplyAction { _ in }, ReplyAction { _ in })
    }
}

final class SwipeBackTests: XCTestCase {
    func testRightwardTravelGoesBack() {
        XCTAssertTrue(SwipeBack.isBackSwipe(CGPoint(x: 10, y: 0)))
        XCTAssertTrue(SwipeBack.isBackSwipe(CGPoint(x: 10, y: -6)))
    }

    func testScrollingAndReplySwipesDoNot() {
        XCTAssertFalse(SwipeBack.isBackSwipe(CGPoint(x: 2, y: 10)))
        XCTAssertFalse(SwipeBack.isBackSwipe(CGPoint(x: 8, y: 8)))
        XCTAssertFalse(SwipeBack.isBackSwipe(CGPoint(x: -10, y: 0)))
    }
}

final class BotFileTests: XCTestCase {
    func testDecodesARowWithoutLimits() throws {
        let json = #"{"files":[{"path":"SOUL.md","title":"Soul","group":"soul","chars":12,"limit":null}]}"#
        let files = try JSONDecoder().decode(BotFileList.self, from: Data(json.utf8)).files
        XCTAssertEqual(files.first?.id, "SOUL.md")
        XCTAssertNil(files.first?.limit)
    }

    func testSearchLooksAtTitleAndDescription() {
        let file = BotFile(path: "skills/a/SKILL.md", title: "Email drafting", group: "skill", subtitle: "Writes replies")
        XCTAssertTrue(file.matches("  "))
        XCTAssertTrue(file.matches("EMAIL"))
        XCTAssertTrue(file.matches("replies"))
        XCTAssertFalse(file.matches("calendar"))
    }
}

final class MarkdownEditingTests: XCTestCase {
    private func kinds(_ text: String) -> [MarkdownSpan.Kind] { MarkdownSyntax.spans(in: text).map(\.kind) }

    func testStylesWithoutTouchingOtherText() {
        XCTAssertTrue(kinds("## Plan").contains(.heading(2)))
        XCTAssertTrue(kinds("a **b** c").contains(.bold))
        XCTAssertTrue(kinds("a _b_ c").contains(.italic))
        XCTAssertFalse(kinds("snake_case_name").contains(.italic))
        XCTAssertEqual(kinds("plain words"), [])
    }

    func testCodeAndFrontmatterAreNotReadAsMarkdown() {
        XCTAssertFalse(kinds("`**x**`").contains(.bold))
        XCTAssertFalse(kinds("```\n# not a heading\n```").contains(.heading(1)))
        XCTAssertEqual(Set(kinds("---\nname: a\n---").map { "\($0)" }), ["frontmatter"])
    }

    func testRangesCountEmojiLikeTheTextView() {
        let text = "👋 **hi**"
        let bold = MarkdownSyntax.spans(in: text).first { $0.kind == .bold }
        XCTAssertEqual(bold?.range, (text as NSString).range(of: "**hi**"))
    }

    private func applied(_ text: String, _ change: MarkdownChange) -> String {
        (text as NSString).replacingCharacters(in: change.range, with: change.text)
    }

    func testBoldWrapsAndUnwraps() {
        let on = MarkdownEdit.wrap("say hi", NSRange(location: 4, length: 2), marker: "**")
        let bolded = applied("say hi", on)
        XCTAssertEqual(bolded, "say **hi**")
        XCTAssertEqual(applied(bolded, MarkdownEdit.wrap(bolded, on.selection, marker: "**")), "say hi")
    }

    func testHeadingCycles() {
        var text = "Title"
        var selection = NSRange(location: 2, length: 0)
        var seen: [String] = []
        for _ in 0..<4 {
            let change = MarkdownEdit.heading(text, selection)
            text = applied(text, change)
            selection = change.selection
            seen.append(text)
        }
        XCTAssertEqual(seen, ["# Title", "## Title", "### Title", "Title"])
    }

    func testBulletsAcrossLinesToggle() {
        let text = "one\ntwo"
        let on = applied(text, MarkdownEdit.bullet(text, NSRange(location: 0, length: 7)))
        XCTAssertEqual(on, "- one\n- two")
        XCTAssertEqual(applied(on, MarkdownEdit.bullet(on, NSRange(location: 0, length: 11))), text)
    }

    func testReturnContinuesAndEndsLists() {
        let next = MarkdownEdit.continuation("- one", NSRange(location: 5, length: 0))
        XCTAssertEqual(next?.text, "\n- ")
        XCTAssertEqual(MarkdownEdit.continuation("3. x", NSRange(location: 4, length: 0))?.text, "\n4. ")
        XCTAssertEqual(MarkdownEdit.continuation("- ", NSRange(location: 2, length: 0))?.text, "")
        XCTAssertNil(MarkdownEdit.continuation("plain", NSRange(location: 5, length: 0)))
    }

    func testEntryDividerSitsOnItsOwnLine() {
        let text = "first"
        XCTAssertEqual(applied(text, MarkdownEdit.entryDivider(text, NSRange(location: 2, length: 0))), "first\n§\n")
    }

    func testReadingHidesSkillHeaderAndSplitsMemory() {
        let skill = BotFileReading(path: "skills/a/SKILL.md", content: "---\nname: a\ndescription: \"Does a\"\n---\n# Body\n")
        XCTAssertEqual(skill.description, "Does a")
        XCTAssertEqual(skill.sections, ["# Body"])
        XCTAssertEqual(BotFileReading(path: "memories/MEMORY.md", content: "one\n§\ntwo").sections, ["one", "two"])
        XCTAssertEqual(BotFileReading(path: "SOUL.md", content: "a\n§\nb").sections, ["a\n§\nb"])
    }
}

final class PairingHelpTests: XCTestCase {
    func testRejectedKeySaysToRunSetup() {
        XCTAssertTrue(PairingHelp.message(for: APIError(status: 401, message: "x")).contains("setup"))
    }

    func testUnreachableMentionsTailscale() {
        XCTAssertTrue(PairingHelp.message(for: URLError(.cannotConnectToHost)).contains("Tailscale"))
    }

    func testOlderBridgeStatusStillDecodes() throws {
        let status = try JSONDecoder().decode(BridgeStatus.self, from: Data(#"{"push":false}"#.utf8))
        XCTAssertNil(status.hermes)
    }
}

@MainActor
final class DemoTests: XCTestCase {
    func testDemoPairsWithoutAServerAndDisconnectLeavesIt() {
        let store = AppStore()
        store.enterDemo()
        XCTAssertTrue(store.isDemo)
        XCTAssertTrue(store.isPaired)
        XCTAssertFalse(store.bots.isEmpty)
        store.disconnect()
        XCTAssertFalse(store.isDemo)
        XCTAssertTrue(store.bots.isEmpty)
    }

    func testChatsOpenWithContentAndAnswerLocally() async throws {
        let store = AppStore()
        store.enterDemo()
        defer { store.disconnect() }
        let chat = ChatModel(bot: try XCTUnwrap(store.bots.first), store: store)
        XCTAssertFalse(chat.lines.isEmpty)
        let before = chat.lines.count
        chat.send("Hello")
        // A made-up bot answers like a real one: it works for a moment, then its words stream in.
        XCTAssertTrue(chat.isRunning)
        XCTAssertNil(chat.errorText)
        for _ in 0..<300 where chat.isRunning { try await Task.sleep(for: .milliseconds(100)) }
        XCTAssertFalse(chat.isRunning)
        XCTAssertEqual(chat.streamingText, "")
        XCTAssertEqual(chat.lines.count, before + 2)
        guard case .assistant(let reply) = chat.lines.last?.kind else { return XCTFail("The bot didn't answer") }
        XCTAssertTrue(reply.contains("This is a demo"))
    }
}

final class VoiceBillingTests: XCTestCase {
    func testAnAPIKeyIsTheDefault() {
        XCTAssertEqual(VoiceCatalog.defaultBilling, "api")
    }

    func testFirstCallUsesWhatIsSetUp() {
        XCTAssertEqual(VoiceCatalog.firstChoice(apiKey: true, subscription: true), "api")
        XCTAssertEqual(VoiceCatalog.firstChoice(apiKey: false, subscription: true), "subscription")
        XCTAssertEqual(VoiceCatalog.firstChoice(apiKey: false, subscription: false), "api")
    }

    func testSubscriptionAppearsOnlyWhenSetUpOrSelected() {
        XCTAssertTrue(VoiceCatalog.offersSubscription(available: true, selected: "api"))
        XCTAssertFalse(VoiceCatalog.offersSubscription(available: false, selected: "api"))
        XCTAssertFalse(VoiceCatalog.offersSubscription(available: nil, selected: "api"))
        XCTAssertTrue(VoiceCatalog.offersSubscription(available: false, selected: "subscription"))
    }
}

final class SetupPromptTests: XCTestCase {
    func testPromptNamesThePackageAndProtectsKeys() {
        XCTAssertTrue(SetupPrompt.text.contains("ellingtonsp/hermit-bridge"))
        XCTAssertTrue(SetupPrompt.text.contains("hermes hermit setup"))
        XCTAssertTrue(SetupPrompt.text.contains("Never show"))
    }
}

@MainActor
final class DashboardSetupTests: XCTestCase {
    func testFindsTheAddressAndCodeInBotText() {
        let found = DashboardSetup.result(in: "In Hermit, enter\nAddress: https://mac.ts.net:8444\nCode: AB23-CD45\n")
        XCTAssertEqual(found?.address, "https://mac.ts.net:8444")
        XCTAssertEqual(found?.code, "AB23-CD45")
    }

    func testFindsThemInsideEscapedEventJSON() {
        let found = DashboardSetup.result(in: #"{"output":"Address: https://m.ts.net:8444\n  Code: 7K2M-9PQR\nThe code"}"#)
        XCTAssertEqual(found?.address, "https://m.ts.net:8444")
        XCTAssertEqual(found?.code, "7K2M-9PQR")
    }

    func testIgnoresTheSetupPromptItself() {
        XCTAssertNil(DashboardSetup.result(in: SetupPrompt.text))
    }
}

final class SetupReplyTests: XCTestCase {
    func testFindsAddressAndCodeInABotReply() {
        let reply = "All done!\n\n**Address:** `https://my-mac.tail1.ts.net:8444`\n**Code:** `AB2C-D3EF`\nIt expires soon."
        let found = SetupReply.find(in: reply)
        XCTAssertEqual(found.address, "https://my-mac.tail1.ts.net:8444")
        XCTAssertEqual(found.code, "AB2C-D3EF")
    }

    func testIgnoresTextWithNoCode() {
        XCTAssertNil(SetupReply.find(in: "Please see https://my-MAC-MINI-ABCD.example.com for setup").code)
        XCTAssertNil(SetupReply.find(in: "Hello there").address)
    }

    func testAddsTheBridgePortToATailscaleName() {
        XCTAssertEqual(SetupReply.address("https://mac.tail1.ts.net/"), "https://mac.tail1.ts.net:8444")
        XCTAssertEqual(SetupReply.address(" mac.tail1.ts.net "), "https://mac.tail1.ts.net:8444")
    }

    func testLeavesOtherAddressesAlone() {
        XCTAssertEqual(SetupReply.address("https://mac.tail1.ts.net:9000"), "https://mac.tail1.ts.net:9000")
        XCTAssertEqual(SetupReply.address("https://hermes.example.com"), "https://hermes.example.com")
    }

    func testAnUnreadableAnswerSaysToCheckTheAddress() {
        let error = DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: ""))
        XCTAssertTrue(PairingHelp.message(for: error).contains("address"))
    }
}

final class PairingSafetyTests: XCTestCase {
    func testTheAddressLineWinsOverAnEarlierLink() {
        let reply = "Installed from https://github.com/ellingtonsp/hermit-bridge.\n\nAddress: https://mac.tail1.ts.net:8444\nCode: AB2C-D3EF"
        let found = SetupReply.find(in: reply)
        XCTAssertEqual(found.address, "https://mac.tail1.ts.net:8444")
        XCTAssertEqual(found.code, "AB2C-D3EF")
    }

    func testATailscaleNameWinsWhenNothingIsLabelled() {
        let reply = "See https://example.com/docs then use https://mac.tail1.ts.net:8444 with AB2C-D3EF"
        XCTAssertEqual(SetupReply.find(in: reply).address, "https://mac.tail1.ts.net:8444")
    }

    func testOnlyATailscaleAddressConnectsWithoutAsking() {
        XCTAssertTrue(SetupReply.isTailscale("https://mac.tail1.ts.net:8444"))
        XCTAssertFalse(SetupReply.isTailscale("https://hermes.example.com"))
        XCTAssertFalse(SetupReply.isTailscale("https://ts.net.example.com"))
    }

    private func entries(_ names: [String]) -> [PairingCode.Entry] {
        names.map { try! JSONDecoder().decode(PairingCode.Entry.self, from: Data("{\"profile\":\"\($0)\",\"key\":\"k\"}".utf8)) }
    }

    func testBotsThatAnswerArePairedWithoutTheOnesThatDont() async {
        let (ready, failure) = await AppStore.answering(entries(["a", "down", "b"]), at: URL(string: "https://x")!, for: 0, check: { entry in
            if entry.profile == "down" { throw APIError(status: 502, message: "") }
        })
        XCTAssertEqual(ready.map(\.profile), ["a", "b"])
        XCTAssertNotNil(failure)
    }

    func testABotStillRestartingIsTriedAgain() async {
        let attempts = Attempts()
        let (ready, failure) = await AppStore.answering(entries(["a"]), at: URL(string: "https://x")!, for: 5, check: { _ in
            if await attempts.next() < 3 { throw APIError(status: 502, message: "") }
        }, pause: .milliseconds(10))
        XCTAssertEqual(ready.count, 1)
        XCTAssertNil(failure)
    }

    private actor Attempts {
        private var count = 0
        func next() -> Int {
            count += 1
            return count
        }
    }
}


final class FileLinkTests: XCTestCase {
    func testAFileNameInBackticksBecomesALink() {
        let linked = FileLinks.link("See `BRIEF-patient-engagement-us.md` for more.")
        XCTAssertEqual(linked, "See [`BRIEF-patient-engagement-us.md`](hermit-file:///open?path=BRIEF-patient-engagement-us.md) for more.")
    }

    func testAFullPathIsShownByItsName() {
        let linked = FileLinks.link("Saved to /Users/me/.hermes/profiles/marketing/cache/BRIEF.md.")
        XCTAssertEqual(linked, "Saved to [BRIEF.md](hermit-file:///open?path=/Users/me/.hermes/profiles/marketing/cache/BRIEF.md).")
    }

    func testThePathSurvivesTheRoundTrip() {
        let path = "~/notes/My (final) plan.md"
        XCTAssertEqual(FileLinks.url(for: path).flatMap(FileLinks.path), path)
        XCTAssertNil(FileLinks.path(from: URL(string: "https://example.com/open?path=x.md")!))
    }

    func testCodeAndOtherThingsAreLeftAlone() {
        for text in ["Run `npm install` first.", "`config.yaml` is fine.", "[docs](https://example.com/a.md)",
                     "Visit https://example.com/files/a.md today", "version 1.2.md3", "`rm -rf build/cache`"] {
            XCTAssertEqual(FileLinks.link(text), text, text)
        }
    }

    func testAFileLinkParsesAsALink() {
        let document = MarkdownDocument("Open `BRIEF.md` now.")
        guard case .paragraph(let value)? = document.blocks.first else { return XCTFail("Expected a paragraph") }
        XCTAssertTrue(value.runs.contains { $0.link.flatMap(FileLinks.path) == "BRIEF.md" })
    }
}

final class FriendlyErrorTests: XCTestCase {
    func testABareStatusGetsWords() {
        XCTAssertTrue(AppStore.friendly(APIError(status: 502, message: "Request failed (502)")).contains("restarting"))
        XCTAssertTrue(AppStore.friendly(APIError(status: 401, message: "Request failed (401)")).contains("Pair it again"))
        XCTAssertFalse(AppStore.friendly(APIError(status: 400, message: "Request failed (400)")).contains("400"))
    }

    func testABareNotFoundGetsWords() {
        XCTAssertTrue(AppStore.friendly(APIError(status: 404, message: "not found")).contains("doesn't have that"))
    }

    func testOnlyAProfileNameIsABot() {
        XCTAssertTrue(Bot.isProfileName("sales-lead"))
        XCTAssertTrue(Bot.isProfileName("default"))
        XCTAssertFalse(Bot.isProfileName("sales-lead.bak-2026-01-01"))
        XCTAssertFalse(Bot.isProfileName("Sales Lead"))
        XCTAssertFalse(Bot.isProfileName(""))
    }

    func testAMessageWrittenForPeoplePassesThrough() {
        XCTAssertEqual(AppStore.friendly(APIError(status: 502, message: "No Gmail account is set up on the Mac.")),
                       "No Gmail account is set up on the Mac.")
    }

    func testARunThatHasGoneStopsTheWait() {
        XCTAssertTrue(ChatModel.runIsGone(APIError(status: 404, message: ""), misses: 1))
        XCTAssertFalse(ChatModel.runIsGone(URLError(.timedOut), misses: 3))
        XCTAssertTrue(ChatModel.runIsGone(URLError(.timedOut), misses: 15))
    }
}

final class InboxFreshnessTests: XCTestCase {
    private func state(unread: Int = 0, working: Bool = false, needs: [String] = []) -> InboxState {
        let list = needs.map { "{\"kind\":\"approval\",\"title\":\"\($0)\"}" }.joined(separator: ",")
        let json = "{\"session\":\"s\",\"unread\":\(unread),\"working\":\(working),\"needs\":[\(list)]}"
        return try! JSONDecoder().decode(InboxState.self, from: Data(json.utf8))
    }

    func testANewOrReadMessageReloadsTheRow() {
        XCTAssertTrue(AppStore.rowIsStale(was: state(unread: 0), now: state(unread: 1)))
        XCTAssertTrue(AppStore.rowIsStale(was: state(unread: 2), now: state(unread: 0)))
        XCTAssertTrue(AppStore.rowIsStale(was: nil, now: state(unread: 1)))
    }

    func testABotFinishingReloadsTheRowEvenWithNothingUnread() {
        XCTAssertTrue(AppStore.rowIsStale(was: state(working: true), now: state(working: false)))
        XCTAssertFalse(AppStore.rowIsStale(was: state(working: false), now: state(working: true)))
    }

    func testAChangeInWhatItNeedsReloadsTheRow() {
        XCTAssertTrue(AppStore.rowIsStale(was: state(), now: state(needs: ["Delete cache"])))
    }

    func testNothingChangingReloadsNothing() {
        XCTAssertFalse(AppStore.rowIsStale(was: state(unread: 1, working: true), now: state(unread: 1, working: true)))
        XCTAssertFalse(AppStore.rowIsStale(was: nil, now: state()))
    }
}

final class SlashCommandTests: XCTestCase {
    private let known = [SlashCommand(name: "/usage", description: "Tokens"), SlashCommand(name: "/undo", description: "Undo"),
                         SlashCommand(name: "/compress", description: "Compact"), SlashCommand(name: "/quit", description: "Quit")]

    func testTypingASlashOffersMatches() {
        XCTAssertEqual(SlashCommand.matches("/u", in: known).map(\.name), ["/usage", "/undo"])
        XCTAssertEqual(SlashCommand.matches("/", in: known).map(\.name), ["/usage", "/undo", "/compress"])
        XCTAssertTrue(SlashCommand.matches("/usage now", in: known).isEmpty)
        XCTAssertTrue(SlashCommand.matches("hello", in: known).isEmpty)
    }

    func testACommandThisDeviceCantRunIsntOfferedButStillGoesToHermesForTheReason() throws {
        let json = #"{"commands":[{"name":"/yolo","description":"Only on a device allowed to use your Mac","allowed":false},{"name":"/usage","description":"Tokens"}]}"#
        let listed = try JSONDecoder().decode(SlashCommand.List.self, from: Data(json.utf8)).commands
        XCTAssertEqual(SlashCommand.matches("/", in: listed).map(\.name), ["/usage"])
        XCTAssertTrue(SlashCommand.matches("/yo", in: listed).isEmpty)
        XCTAssertEqual(SlashCommand.command(in: "/yolo", known: listed), "/yolo")
    }

    func testOnlyAKnownCommandIsRunAsOne() {
        XCTAssertEqual(SlashCommand.command(in: " /usage ", known: known), "/usage")
        XCTAssertEqual(SlashCommand.command(in: "/compress focus on billing", known: known), "/compress focus on billing")
        XCTAssertNil(SlashCommand.command(in: "/tmp/notes.md is the file", known: known))
        XCTAssertNil(SlashCommand.command(in: "/usage\nand more", known: known))
        XCTAssertNil(SlashCommand.command(in: "/quit", known: known))
        XCTAssertNil(SlashCommand.command(in: "use /usage", known: known))
    }

    func testTheSkillsListDecodesFromItsEnvelope() throws {
        struct List: Decodable { let data: [Skill] }
        let json = #"{"object":"list","data":[{"name":"briefing","description":"Morning notes"}]}"#
        XCTAssertEqual(try JSONDecoder().decode(List.self, from: Data(json.utf8)).data.first?.name, "briefing")
    }

    func testARoutineNeedsAllThreeParts() {
        var draft = RoutineDraft(profile: "default")
        XCTAssertFalse(draft.isComplete)
        draft.name = "Briefing"; draft.prompt = "  "
        XCTAssertFalse(draft.isComplete)
        draft.prompt = "Summarize my inbox."
        XCTAssertTrue(draft.isComplete)
        draft.rhythm = .weekly; draft.days = []
        XCTAssertFalse(draft.isComplete)
        draft.rhythm = .custom; draft.custom = ""
        XCTAssertFalse(draft.isComplete)
    }
}

final class RoutineScheduleTests: XCTestCase {
    private func words(_ cron: String) -> String { RoutineSchedule.parse(cron).description }
    private func t(_ hour: Int, _ minute: Int = 0) -> String { RoutineSchedule.time(hour, minute) }

    func testCronLinesReadAsPlainSchedules() {
        XCTAssertEqual(words("0 7 * * *"), "Daily at \(t(7))")
        XCTAssertEqual(words("30 17 * * *"), "Daily at \(t(17, 30))")
        XCTAssertEqual(words("0 18 * * 0"), "Sundays at \(t(18))")
        XCTAssertEqual(words("0 9 * * 1-5"), "Weekdays at \(t(9))")
        XCTAssertEqual(words("0 9 * * 1,3,5"), "Mon, Wed and Fri at \(t(9))")
        XCTAssertEqual(words("0 10 * * 6,0"), "Weekends at \(t(10))")
        XCTAssertEqual(words("0 8 1 * *"), "Monthly on the 1st at \(t(8))")
        XCTAssertEqual(words("*/15 * * * *"), "Every 15 minutes")
        XCTAssertEqual(words("0 * * * *"), "Every hour")
        XCTAssertEqual(words("0 */6 * * *"), "Every 6 hours")
    }

    func testRepeatsInsideWorkingHoursAreDescribedToo() {
        XCTAssertEqual(words("*/5 7-20 * * *"), "Every 5 minutes, \(t(7)) to \(t(21))")
        XCTAssertEqual(words("0 8-21 * * *"), "Every hour, \(t(8)) to \(t(21))")
        XCTAssertEqual(words("0,30 8-21 * * *"), "Every 30 minutes, \(t(8)) to \(t(22))")
        XCTAssertEqual(words("*/10 9-17 * * 1-5"), "Every 10 minutes, \(t(9)) to \(t(18)), on weekdays")
    }

    func testAnythingElseIsShownAsWritten() {
        for odd in ["every 2h", "5 4 * 6 *", "0 0 1,15 * 1", "not a schedule"] {
            XCTAssertEqual(words(odd), odd)
        }
    }

    func testAPickedScheduleGoesBackToTheSameCronLine() {
        for cron in ["0 7 * * *", "0 18 * * 0", "30 9 * * 1-5", "0 9 * * 1,3,5", "0 8 1 * *", "*/15 * * * *", "0 * * * *", "0 */6 * * *"] {
            XCTAssertEqual(RoutineSchedule.parse(cron).cron, cron)
            var draft = RoutineDraft(profile: "default")
            draft.adopt(RoutineSchedule.parse(cron))
            XCTAssertEqual(draft.schedule.cron, cron, cron)
        }
        XCTAssertEqual(RoutineSchedule.parse("every 2h").cron, "every 2h")
    }

    func testStoredSchedulesOfEveryKindAreDescribed() {
        XCTAssertEqual(RoutineSchedule.describe(kind: "cron", expr: "0 15 * * 4", minutes: nil, runAt: nil, display: "every thursday 3pm"),
                       "Thursdays at \(t(15))")
        XCTAssertEqual(RoutineSchedule.describe(kind: "interval", expr: nil, minutes: 120, runAt: nil, display: "every 2h"), "Every 2 hours")
        XCTAssertEqual(RoutineSchedule.describe(kind: "interval", expr: nil, minutes: 45, runAt: nil, display: nil), "Every 45 minutes")
        XCTAssertNil(RoutineSchedule.describe(kind: nil, expr: nil, minutes: nil, runAt: nil, display: nil))
    }

    func testTheNextRunIsSaidTheWayPeopleSayIt() {
        let calendar = Calendar.current
        let now = calendar.date(from: DateComponents(year: 2026, month: 11, day: 9, hour: 10))!
        func at(day: Int, hour: Int) -> Date { calendar.date(from: DateComponents(year: 2026, month: 11, day: day, hour: hour))! }
        XCTAssertEqual(RoutineSchedule.upcoming(at(day: 9, hour: 18), now: now), "Today at \(t(18))")
        XCTAssertEqual(RoutineSchedule.upcoming(at(day: 10, hour: 7), now: now), "Tomorrow at \(t(7))")
        XCTAssertEqual(RoutineSchedule.upcoming(at(day: 13, hour: 7), now: now), "Friday at \(t(7))")
        XCTAssertTrue(RoutineSchedule.upcoming(at(day: 25, hour: 7), now: now).hasPrefix("Nov 25"))
    }

    func testAJobDecodesItsScheduleAndReadsItBack() throws {
        let json = #"{"id":"6957529d4dd7","name":"family-week-ahead","schedule":{"kind":"cron","expr":"0 18 * * 0","display":"0 18 * * 0"},"schedule_display":"0 18 * * 0","enabled":true,"state":"scheduled","next_run_at":"2026-11-15T18:00:00-08:00","last_status":"ok","prompt":"Plan the week"}"#
        let job = try JSONDecoder().decode(Job.self, from: Data(json.utf8))
        XCTAssertEqual(job.scheduleWords, "Sundays at \(t(18))")
        XCTAssertEqual(job.scheduleText, "0 18 * * 0")
        XCTAssertNotNil(job.nextRun)
        XCTAssertFalse(job.failed)
    }
}

final class HelperProgressTests: XCTestCase {
    private func job(_ tasks: String) throws -> HelperJobs.Job {
        try JSONDecoder().decode(HelperJobs.Job.self, from: Data(#"{"id":"deleg_1","started":1,"running":true,"tasks":[\#(tasks)]}"#.utf8))
    }

    func testAJobFollowsThePartStillWorking() throws {
        let found = try job(#"{"goal":"A","status":"completed","seconds":4,"summary":"ok","now":"Reading","steps":3},"#
                            + #"{"goal":"B","status":"running","seconds":null,"summary":null,"now":"Searching the web","steps":5,"tool":"web_search","said":"Found two sources.","problems":1}"#)
        XCTAssertEqual(found.current?.goal, "B")
        XCTAssertEqual(found.current?.said, "Found two sources.")
        XCTAssertEqual(found.progress, "1 of 2 done · 8 steps")
    }

    func testOlderMacsWithoutTheNewFieldsStillDecode() throws {
        let found = try job(#"{"goal":"A","status":"running","seconds":null,"summary":null,"now":null,"steps":1}"#)
        XCTAssertNil(found.current?.tool)
        XCTAssertEqual(found.progress, "1 step")
    }

    func testAStepShowsItsToolsIcon() throws {
        let step = try JSONDecoder().decode(HelperJobs.Step.self, from: Data(#"{"at":"10:00:01","kind":"step","text":"Searching","tool":"web_search"}"#.utf8))
        XCTAssertEqual(step.symbol, ActivityIcon.symbol(forTool: "web_search"))
        let plain = try JSONDecoder().decode(HelperJobs.Step.self, from: Data(#"{"at":"10:00:01","kind":"step","text":"Working"}"#.utf8))
        XCTAssertEqual(plain.symbol, "gearshape")
    }

    func testTheSetupBannerNamesTheBots() {
        XCTAssertEqual(HomeView.needsSetup(["Therapist"]), "Therapist needs setup")
        XCTAssertEqual(HomeView.needsSetup(["Therapist", "Coach"]), "Therapist and Coach need setup")
        XCTAssertEqual(HomeView.needsSetup(["A", "B", "C"]), "3 bots need setup")
    }
}

final class NewSkillTests: XCTestCase {
    func testASkillFileHasTheHeaderHermesNeeds() {
        // Mirrors the Mac's check: a header between --- lines with a name and a description.
        XCTAssertEqual(SkillWriter.slug("Weekly Digest!"), "weekly-digest")
        XCTAssertEqual(SkillWriter.slug("  Café   notes 2 "), "caf-notes-2")
        let text = SkillWriter.document(name: "Weekly Digest", summary: "Use on Fridays\nfor the team", steps: "1. Gather.\n2. Send.")
        XCTAssertTrue(text.hasPrefix("---\nname: weekly-digest\ndescription: Use on Fridays for the team\n---\n"))
        XCTAssertTrue(text.contains("# Weekly Digest"))
        XCTAssertTrue(text.hasSuffix("2. Send.\n"))
    }
}

final class VoiceBusyModeTests: XCTestCase {
    override func tearDown() { UserDefaults.standard.removeObject(forKey: BusySend.voiceKey) }

    func testCallsSteerUnlessToldOtherwise() {
        UserDefaults.standard.removeObject(forKey: BusySend.voiceKey)
        XCTAssertEqual(BusySend.forVoice, .steer)
        UserDefaults.standard.set("queue", forKey: BusySend.voiceKey)
        XCTAssertEqual(BusySend.forVoice, .queue)
        UserDefaults.standard.set("nonsense", forKey: BusySend.voiceKey)
        XCTAssertEqual(BusySend.forVoice, .steer)
    }
}

final class RunErrorTests: XCTestCase {
    func testAModelSignInFailureSaysWhatToDo() {
        let raw = "\"Could not resolve authentication method. Expected one of api_key, auth_token, or credentials to be set.\""
        let words = ChatModel.plainRunError(raw, bot: "Therapist")
        XCTAssertTrue(words.hasPrefix("Therapist couldn't sign in to its model."))
        XCTAssertFalse(words.contains("api_key"))
    }

    func testLimitsAndMissingModelsAreNamed() {
        XCTAssertTrue(ChatModel.plainRunError("Error code: 429 rate_limit_error", bot: "Sales").contains("busy or over its limit"))
        XCTAssertTrue(ChatModel.plainRunError("model_not_found: anthropic/claude-x", bot: "Sales").contains("isn't available"))
    }

    func testAnythingElsePassesThroughAndNothingGetsADefault() {
        XCTAssertEqual(ChatModel.plainRunError("The tool timed out.", bot: "Sales"), "The tool timed out.")
        XCTAssertEqual(ChatModel.plainRunError(nil, bot: "Sales"), "Sales couldn't finish that reply.")
    }
}

final class CallStatusTests: XCTestCase {
    func testOnlyWhatThePhoneKnowsIsSentAsStatus() {
        XCTAssertNil(CallContext.status(needs: [], working: nil))
        let text = CallContext.status(needs: ["Draft ready: Moving our call"], working: "Checking your inbox")
        XCTAssertEqual(text, "Waiting on the caller:\n- Draft ready: Moving our call\n\nWorking on right now: Checking your inbox")
    }
}

final class MiniAppTests: XCTestCase {
    func testSettingsSummariseABotsBarAndServers() {
        XCTAssertEqual(BarAndAppsSettingsView.barSummary(nil, loaded: false), "Loading")
        XCTAssertEqual(BarAndAppsSettingsView.barSummary(nil, loaded: true), "Not available. Update Hermit on your Mac.")
        let sources = BarSettings.Sources(bot: true, feed: true, app: true)
        XCTAssertEqual(BarAndAppsSettingsView.barSummary(BarSettings(show: false, sources: sources, values: [], text: "69°"), loaded: true), "Hidden")
        XCTAssertEqual(BarAndAppsSettingsView.barSummary(BarSettings(show: true, sources: sources, values: [], text: "69°"), loaded: true), "69°")
        XCTAssertEqual(BarAndAppsSettingsView.barSummary(BarSettings(show: true, sources: sources, values: []), loaded: true), "Nothing pinned yet")
        XCTAssertEqual(BarAndAppsSettingsView.serverSummary(.init(state: "needs_ok")), "Its server is waiting for your OK")
        XCTAssertEqual(BarAndAppsSettingsView.serverSummary(.init(state: "stopped", problem: "It's waiting for TESLA_TOKEN.")), "It's waiting for TESLA_TOKEN.")
    }

    func testMiniAppColoursComeInPairsInBothModes() {
        // The accent flips between near black and near white, so text on it has to flip the other way.
        let dark = MiniAppRules.theme(isDark: true), light = MiniAppRules.theme(isDark: false)
        XCTAssertTrue(dark.contains("--hermit-accent: #f0f0f0;") && dark.contains("--hermit-on-accent: #121212;"))
        XCTAssertTrue(light.contains("--hermit-accent: #121212;") && light.contains("--hermit-on-accent: #ffffff;"))
        for theme in [dark, light] {
            XCTAssertTrue(theme.contains(":where(button"))
            XCTAssertTrue(theme.contains("color: var(--hermit-on-accent)"))
        }
    }

    func testAMiniAppsServerIsRead() throws {
        let app = try JSONDecoder().decode(MiniApp.self, from: Data(#"{"name": "home", "title": "Home", "icon": null, "server": {"state": "needs_ok"}}"#.utf8))
        XCTAssertEqual(app.server?.state, "needs_ok")
        XCTAssertNil(try JSONDecoder().decode(MiniApp.self, from: Data(#"{"name": "home", "title": "Home"}"#.utf8)).server)
        let json = #"{"state": "stopped", "problem": "It's waiting for TESLA_TOKEN.", "command": "python3 server.py", "secrets": [{"name": "TESLA_TOKEN", "have": false, "allowed": true}], "log": "started"}"#
        let server = try JSONDecoder().decode(MiniAppServer.self, from: Data(json.utf8))
        XCTAssertEqual(server.secrets?.map(\.name), ["TESLA_TOKEN"])
        XCTAssertFalse(server.needsOK)
        XCTAssertEqual(MiniAppServerPanel.status(server), "Not running")
        XCTAssertEqual(MiniAppServerPanel.status(MiniAppServer(state: "needs_ok")), "Waiting for your OK")
    }

    func testStatusBarSettingsAreReadAndPacesAreWorded() throws {
        let json = #"{"show": true, "sources": {"bot": true, "feed": false, "app": true}, "text": "69°", "values": [{"key": "temp", "text": "69°", "source": "feed", "hidden": false}], "feed": {"host": "api.example.com", "every": 300, "at": null, "problem": null}}"#
        let settings = try JSONDecoder().decode(BarSettings.self, from: Data(json.utf8))
        XCTAssertEqual(settings.values.map(\.key), ["temp"])
        XCTAssertEqual(settings.feed?.host, "api.example.com")
        XCTAssertFalse(settings.sources.feed)
        XCTAssertNil(try JSONDecoder().decode(BarSettings.self, from: Data(#"{"show": false, "sources": {"bot": true, "feed": true, "app": true}, "values": [], "feed": null, "text": null}"#.utf8)).feed)
        XCTAssertEqual([60, 300, 3600, 7200].map(StatusBarSheet.pace), ["Every minute", "Every 5 minutes", "Every hour", "Every 2 hours"])
    }

    func testAPageMayOnlyAskForAFewThings() {
        XCTAssertEqual(MiniAppMessage.parse(["type": "close"]), .close)
        XCTAssertEqual(MiniAppMessage.parse(["type": "haptic"]), .haptic)
        XCTAssertEqual(MiniAppMessage.parse(["type": "status", "values": ["Door": "open", "count": 3, "skip": ["no"]]]),
                       .status(["door": "open", "count": "3"]))
        XCTAssertNil(MiniAppMessage.parse(["type": "status", "values": "open"]))
        XCTAssertNil(MiniAppMessage.parse(["type": "status", "values": [String: Any]()]))
        XCTAssertEqual(MiniAppMessage.parse(["type": "send", "text": "  Lock the doors  "]), .send("Lock the doors"))
        XCTAssertEqual(MiniAppMessage.parse(["type": "open", "url": "https://example.com/a"]), .open(URL(string: "https://example.com/a")!))
    }

    func testAnythingElseFromAPageIsIgnored() {
        for body: Any in [["type": "send", "text": "   "], ["type": "open", "url": "tel:911"], ["type": "open", "url": "file:///etc/hosts"],
                          ["type": "readKeys"], ["text": "no type"], "just a string", 7] {
            XCTAssertNil(MiniAppMessage.parse(body))
        }
        guard case .send(let text)? = MiniAppMessage.parse(["type": "send", "text": String(repeating: "x", count: 9000)]) else { return XCTFail() }
        XCTAssertEqual(text.count, 4000)
    }

    func testTheWebViewStaysInsideTheAppsFolder() {
        let home = "https://mac.ts.net:8444/app/apps/TICKET/"
        XCTAssertTrue(MiniAppRules.stays(URL(string: home + "index.html")!, inside: home))
        XCTAssertTrue(MiniAppRules.stays(URL(string: home + "img/a.png")!, inside: home))
        for outside in ["https://mac.ts.net:8444/app/bots", "https://mac.ts.net:8444/v1/runs", "https://example.com/",
                        "https://mac.ts.net:8444/app/apps/OTHER/index.html", home + "../../bots"] {
            XCTAssertFalse(MiniAppRules.stays(URL(string: outside)!, inside: home), outside)
        }
    }

    func testControlsDecodeAStatusAndApps() throws {
        let json = #"{"running":false,"generation":1,"pending":[],"context":null,"model":"m","status":{"text":"81% · 88%","app":"home-os"},"apps":[{"name":"home-os","title":"Home OS","icon":"house"},{"name":"x-y","title":"X","icon":"not.a.real.symbol"}]}"#
        let controls = try JSONDecoder().decode(ChatControls.self, from: Data(json.utf8))
        XCTAssertEqual(controls.status, PinnedStatus(text: "81% · 88%", url: nil, app: "home-os"))
        XCTAssertEqual(controls.apps?.map(\.symbol), ["house", "square.grid.2x2"])
        let old = try JSONDecoder().decode(ChatControls.self, from: Data(#"{"running":false,"generation":1,"pending":[],"context":null,"model":"m"}"#.utf8))
        XCTAssertNil(old.status)
        XCTAssertNil(old.apps)
    }
}

final class CallAddressTests: XCTestCase {
    private let answer = [
        "v=0", "m=audio 9 UDP/TLS/RTP/SAVPF 111",
        "a=candidate:1 1 udp 2130706431 20.168.48.117 3478 typ host",
        "a=candidate:2 1 tcp 1671430143 20.168.48.117 443 typ host tcptype passive",
        "a=candidate:3 1 udp 2130706431 2603:1030::5 3478 typ host",
        "a=mid:0", "",
    ].joined(separator: "\r\n")

    func testAnIPv6OnlyNetworkGetsATwinForEachIPv4Address() {
        let wide = CallAddresses.widened(answer) { $0 == "20.168.48.117" ? "64:ff9b::14a8:3075" : nil }
        let lines = wide.components(separatedBy: "\r\n")
        XCTAssertEqual(lines[2], "a=candidate:1 1 udp 2130706431 20.168.48.117 3478 typ host")
        XCTAssertEqual(lines[3], "a=candidate:16 1 udp 2130706431 64:ff9b::14a8:3075 3478 typ host")
        XCTAssertEqual(lines[5], "a=candidate:26 1 tcp 1671430143 64:ff9b::14a8:3075 443 typ host tcptype passive")
        XCTAssertEqual(lines.count, 9)
        XCTAssertTrue(wide.hasSuffix("a=mid:0\r\n"))
    }

    func testAnyOtherNetworkLeavesTheAnswerAlone() {
        XCTAssertEqual(CallAddresses.widened(answer) { _ in nil }, answer)
    }

    func testAnAddressIsLookedUpOnce() {
        var asked = 0
        _ = CallAddresses.widened(answer) { _ in asked += 1; return nil }
        XCTAssertEqual(asked, 1)
    }
}

final class SilentReplyTests: XCTestCase {
    private func rows(_ json: String) -> [TranscriptMessage] {
        try! JSONDecoder().decode([TranscriptMessage].self, from: Data(json.utf8))
    }

    /// A bot's [SILENT] showed in the chat and as the inbox's newest line, though Hermes never sent it.
    func testASilentReplyNeverShows() {
        let lines = ChatModel.buildLines(rows(#"""
        [{"id": "1", "role": "assistant", "tool_calls": [], "content": "Here you go."},
         {"id": "2", "role": "assistant", "tool_calls": [], "content": "[SILENT]"},
         {"id": "3", "role": "assistant", "tool_calls": [], "content": " NO_REPLY "},
         {"id": "4", "role": "assistant", "tool_calls": [], "content": "Kept quiet", "display_kind": "hidden"}]
        """#))
        XCTAssertEqual(lines.compactMap { if case .assistant(let text) = $0.kind { text } else { nil } }, ["Here you go."])
    }

    func testWordsAfterTheTokenStillShow() {
        let lines = ChatModel.buildLines(rows(#"[{"id": "1", "role": "assistant", "tool_calls": [], "content": "[SILENT] but with words"}]"#))
        XCTAssertEqual(lines.compactMap { if case .assistant(let text) = $0.kind { text } else { nil } }, ["[SILENT] but with words"])
        XCTAssertTrue(ChatModel.isSilentReply("[SILENT]", kind: nil))
        XCTAssertFalse(ChatModel.isSilentReply("Done.", kind: nil))
    }
}

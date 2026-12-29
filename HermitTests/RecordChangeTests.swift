import Foundation
import Testing
@testable import Hermit

struct RecordChangeTests {
    private func page(_ json: String) throws -> SubjectPage {
        try JSONDecoder().decode(SubjectPage.self, from: Data(json.utf8))
    }

    @Test func anOlderBridgeOffersNeitherUpdateNorChanges() throws {
        let old = try page(#"{"subject": "Acme deal", "items": [], "record": {"source": "Acme CRM", "stage": "Intro", "fields": []}}"#)
        #expect(old.update == nil)
        #expect(old.record?.can_change == nil)
        #expect(old.checked == nil)
    }

    @Test func thePageIsAsOldAsItsOldestPart() throws {
        let read = try page(#"""
        {"subject": "Acme deal", "items": [], "record": {"source": "Acme CRM", "checked": 100}, "brief": {"at": 500},
         "update": {"running": true, "steps": [{"key": "record", "label": "Reading Acme CRM", "done": true},
         {"key": "connectors", "label": "Searching Notes", "done": false}, {"key": "brief", "label": "Checking mail and cards", "done": false}]}}
        """#)
        #expect(read.checked == Date(timeIntervalSince1970: 100))
        #expect(read.update?.words == "Searching Notes, checking mail and cards")
    }

    @Test func aFieldKnowsADayAndAValueThatMayBeCut() {
        let day = SubjectPage.Source.Field(label: "Next Step Due", value: "2026-12-12")
        #expect(day.day.map { SubjectPage.Source.Field.written($0) } == "2026-12-12")
        #expect(day.shown != day.value)
        let words = SubjectPage.Source.Field(label: "Next Step", value: "Call on 2026-12-12")
        #expect(words.day == nil)
        #expect(words.shown == words.value)
        #expect(!words.mayBeCut)
        #expect(SubjectPage.Source.Field(label: "Next Step", value: String(repeating: "x", count: 1200)).mayBeCut)
    }

    @Test func aChangeIsFoundByItsField() throws {
        let record = try page(#"""
        {"subject": "Acme deal", "items": [], "record": {"source": "Acme CRM", "stage": "Intro", "can_change": true,
         "fields": [{"label": "Stage", "value": "Intro"}, {"label": "Owner", "value": "Sam"}],
         "changes": [{"field": "Stage", "to": "Demo", "state": "failed", "problem": "Not a choice."}]}}
        """#).record
        #expect(record?.stageField?.label == "Stage")
        #expect(record?.change("Stage")?.problem == "Not a choice.")
        #expect(record?.change("Owner") == nil)
    }
}

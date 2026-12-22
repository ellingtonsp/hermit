import Foundation
import Testing
@testable import Hermit

/// A project made from a brief: what the bridge answers, and how its page reads.
struct NewProjectTests {
    private func decode<T: Decodable>(_ type: T.Type, _ json: String) throws -> T {
        try JSONDecoder().decode(type, from: Data(json.utf8))
    }

    @Test func saysWhichProjectYouAlreadyHave() throws {
        #expect(try decode(NewProject.self, #"{"made": "Taxes 2026"}"#).made == "Taxes 2026")
        func place(_ rest: String) throws -> String? {
            try decode(NewProject.self, "{\"match\": {\"name\": \"Acme deal\"\(rest)}}").match?.place
        }
        #expect(try place(#", "state": "archived", "area": "Sales""#) == "Archived, in Sales")
        #expect(try place(#", "state": "active", "area": "Sales""#) == "In Sales")
        #expect(try place(#", "state": "quiet", "area": null"#) == "Quiet")
        #expect(try place("") == "Active")
    }

    @Test func aPageReadsWithAndWithoutWhatsNew() throws {
        let page = try decode(SubjectPage.self, """
            {"subject": "Taxes 2026", "items": [], "own_due": true, "due": {"date": "2027-04-01"},
             "update": {"running": true, "build": true, "steps": [{"key": "chats", "label": "Reading your chats", "done": true}]},
             "brief": {"line": "", "questions": ["Who files it?"], "information": [{"text": "Two forms missing.", "evidence": [
                {"kind": "you", "title": "What you wrote", "at": 1}, {"kind": "talk", "title": "Forms", "at": 1, "profile": "a"},
                {"kind": "note", "title": "Sheet", "at": 1}, {"kind": "note", "title": "Sheet", "at": 1, "url": "https://a.example"}]}]}}
            """)
        #expect(page.update?.build == true && page.own_due == true && page.due?.date == "2027-04-01")
        #expect(page.brief?.questions == ["Who files it?"])
        #expect(page.brief?.information?.first?.evidence.map(\.leads) == [false, true, false, true])
        let older = try decode(SubjectPage.self, #"{"subject": "Taxes 2026", "items": []}"#)
        #expect(older.own_due == nil && older.update == nil)
    }

    @Test func aDateIsSetAndTakenOff() {
        #expect(ProjectChange.due("2027-04-01").fields["due"] as? String == "2027-04-01")
        #expect(ProjectChange.due(nil).fields["due"] as? String == "")
    }

    @Test func aDateInNoAreaShowsInNextUp() throws {
        let day = SubjectPage.Source.Field.written(.now)
        let list = try decode(ProjectList.self, """
            {"projects": [{"slug": "taxes", "name": "Taxes", "state": "active", "cards": 0, "waiting": 0, "bots": [], "tasks": 0,
              "at": 1, "building": true, "due": {"date": "\(day)"}}], "areas": [], "builds": true}
            """)
        #expect(DueGroups.nextUp(list).today.map(\.name) == ["Taxes"])
        #expect(list.builds == true && list.projects.first?.building == true)
    }
}

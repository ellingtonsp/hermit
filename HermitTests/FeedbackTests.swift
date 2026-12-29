import Foundation
import Testing
@testable import Hermit

struct FeedbackTests {
    private func report(_ files: [Feedback.File] = [], reply: String = "") -> Feedback {
        Feedback(id: UUID(), kind: .idea, text: "Folders", reply: reply, facts: ["build": "57"], files: files)
    }

    @Test func itCarriesWhatWasWrittenAndNothingItWasnt() throws {
        let sent = report([.init(name: "a.json", data: Data("{}".utf8))])
        let request = try sent.request()
        let body = try #require(JSONSerialization.jsonObject(with: request.httpBody ?? Data()) as? [String: Any])
        #expect(request.httpMethod == "POST")
        #expect(request.value(forHTTPHeaderField: "Authorization") == nil)
        #expect(Set(body.keys) == ["id", "kind", "text", "build", "files"])
        #expect(body["id"] as? String == sent.id.uuidString.lowercased())
        #expect((body["files"] as? [[String: String]])?.first == ["name": "a.json", "data": "e30="])
    }

    @Test func whatIsTooBigIsLeftOutAndTheRestGoes() {
        let big = Feedback.File(name: "big", data: Data(count: Feedback.maxBytes)), small = Feedback.File(name: "small", data: Data(count: 10))
        #expect(Feedback.fitting([small, big, small]).map(\.name) == ["small", "small"])
        #expect(Feedback.fitting(Array(repeating: small, count: 12)).count == Feedback.maxFiles)
    }

    @Test func aReplyAddressIsOptionalButMustBeOne() {
        #expect(Feedback.canReply(to: ""))
        #expect(Feedback.canReply(to: "pat@example.com"))
        #expect(!Feedback.canReply(to: "pat"))
        #expect(!Feedback.canReply(to: "pat@example"))
    }

    @Test func aCrashIsOfferedOnceAndAHangNever() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let suite = "feedback-tests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        func add(_ name: String, _ json: String) throws -> URL {
            let file = folder.appending(path: name)
            try Data(json.utf8).write(to: file)
            return file
        }
        #expect(!CrashOffer.isDue([], defaults: defaults))
        let hang = try add("crash-1000000001.json", #"{"hangDiagnostics":[{}]}"#)
        #expect(!CrashOffer.isDue([hang], defaults: defaults))
        let crash = try add("crash-1000000002.json", #"{"crashDiagnostics":[{}]}"#)
        #expect(CrashOffer.isDue([crash, hang], defaults: defaults))
        #expect(!CrashOffer.isDue([crash, hang], defaults: defaults))
    }
}

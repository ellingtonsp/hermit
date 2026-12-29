import Foundation

/// A problem, an idea or a question for the people who make Hermit, sent from inside the app when someone taps
/// Send. It goes through Hermit's relay into a private list, never through the person's own server or bots.
struct Feedback: Sendable {
    enum Kind: String, CaseIterable, Sendable {
        case problem, idea, question, crash

        /// The ones to choose from. A crash is only offered after one.
        static let choices: [Kind] = [.problem, .idea, .question]

        var title: String {
            switch self {
            case .problem: "Problem"
            case .idea: "Idea"
            case .question: "Question"
            case .crash: "Crash"
            }
        }

        var prompt: String {
            switch self {
            case .problem: "What happened, and what did you expect?"
            case .idea: "What would make Hermit better?"
            case .question: "What would you like to know?"
            case .crash: "What were you doing? You can leave this empty."
            }
        }

        var example: String {
            switch self {
            case .problem: "It froze when I…"
            case .idea: "I wish I could…"
            case .question: "How do I…"
            case .crash: "I had just tapped…"
            }
        }
    }

    struct File: Sendable {
        let name: String
        let data: Data
    }

    enum Failure: LocalizedError {
        case tooMany, notSent

        var errorDescription: String? {
            switch self {
            case .tooMany: "A few reports just went. Try again in a minute."
            case .notSent: "It couldn't be sent just now. Nothing was lost: try again, or email it."
            }
        }
    }

    /// The same for every try at one report, so a second try can't file it twice.
    let id: UUID
    let kind: Kind
    let text: String
    let reply: String
    let facts: [String: String]
    let files: [File]

    static let maxFiles = 7
    static let maxBytes = 2_900_000

    private static var address: URL {
        #if DEBUG
        // HERMES_FEEDBACK=http://127.0.0.1:8662 sends reports to a stand-in.
        if let stand = ProcessInfo.processInfo.environment["HERMES_FEEDBACK"].flatMap(URL.init(string:)) { return stand }
        #endif
        return URL(string: "https://hermit-relay.vercel.app/api/feedback")!
    }

    /// As many as the relay takes, in order, leaving out any that would go over.
    static func fitting(_ files: [File]) -> [File] {
        var room = maxBytes
        return Array(files.filter { file in
            guard file.data.count <= room else { return false }
            room -= file.data.count
            return true
        }.prefix(maxFiles))
    }

    func request() throws -> URLRequest {
        var fields: [String: Any] = facts
        fields["id"] = id.uuidString.lowercased()
        fields["kind"] = kind.rawValue
        fields["text"] = text
        if !reply.isEmpty { fields["reply"] = reply }
        fields["files"] = Self.fitting(files).map { ["name": $0.name, "data": $0.data.base64EncodedString()] }
        var request = URLRequest(url: Self.address, timeoutInterval: 60)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: fields)
        return request
    }

    func send() async throws {
        let answer = try? await URLSession(configuration: .ephemeral).data(for: request())
        switch (answer?.1 as? HTTPURLResponse)?.statusCode {
        case 200: return
        case 429: throw Failure.tooMany
        default: throw Failure.notSent
        }
    }

    /// A reply address is optional, but one that can't be written to is worth pointing out.
    static func canReply(to address: String) -> Bool {
        address.isEmpty || address.wholeMatch(of: /[^\s@<>]+@[^\s@<>]+\.[^\s@<>]+/) != nil
    }
}

/// After Hermit closed by itself, offers once to send Apple's report of it. Nothing goes without a tap.
enum CrashOffer {
    private static let key = "feedback.crashOffered"

    /// Whether Apple's file holds a crash, and not only a hang or heavy use, which nobody would have noticed as one.
    static func isCrash(_ json: Data) -> Bool {
        let found = (try? JSONSerialization.jsonObject(with: json)) as? [String: Any]
        return (found?["crashDiagnostics"] as? [Any])?.isEmpty == false
    }

    /// True once for each new crash.
    static func isDue(_ files: [URL] = Diagnostics.crashFiles, defaults: UserDefaults = .standard) -> Bool {
        let offered = defaults.string(forKey: key) ?? ""
        guard let newest = files.map(\.lastPathComponent).max(), newest > offered else { return false }
        let due = files.contains { file in
            file.lastPathComponent > offered && (try? Data(contentsOf: file)).map(isCrash) == true
        }
        defaults.set(newest, forKey: key)
        return due
    }
}

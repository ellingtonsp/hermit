import Foundation

/// What Hermit may watch on its own, without being asked: sources on the phone and the Mac, and each bot's
/// connectors. Everything is off until the owner turns it on. The Mac holds the switches and enforces them,
/// and only a device's own key can turn one on.
struct Watching: Codable, Equatable {
    struct Source: Codable, Equatable, Identifiable {
        let id: String
        let title: String
        let detail: String
        /// "phone" or "mac": where it's read.
        let `where`: String
        /// What reads it today. Empty when nothing does yet.
        let uses: [String]
        var on: Bool
        /// The bots allowed to read it for themselves. Nil for a source only Hermit's own features read.
        var readers: [String]?

        /// What's read, in full. The computer's own line leaves some of it out for these, or says Mac on a server.
        var about: String {
            switch id {
            case "mail": "Gmail on your \(Host.name): who it's from, the subject and first lines, or the whole message for Projects"
            case "google-calendar": "Meetings on your \(Host.name)'s Google accounts: when, where, the title, the description and who's invited"
            case "location": "Arrivals and departures at places you've saved, kept on your \(Host.name) for up to a week. A Tidings run keeps what it was given for as long as you keep run data"
            default: detail
            }
        }

        /// False while nothing reads it, so a switch for it would do nothing.
        var isRead: Bool { !uses.isEmpty }

        /// Project pages read these two as well. A computer from before they followed this switch doesn't list them.
        var readBy: [String] {
            ["mail", "google-calendar"].contains(id) && !uses.contains { $0.localizedCaseInsensitiveContains("project") } ? uses + ["Projects"] : uses
        }
    }

    struct Connector: Codable, Equatable, Identifiable {
        let name: String
        /// Signed in and working, as far as the bot's gateway says.
        let ready: Bool
        var on: Bool
        var id: String { name }
    }

    struct Bot: Codable, Equatable, Identifiable {
        let bot: String
        let title: String
        /// False when the bot's gateway didn't answer, so its connectors couldn't be listed.
        let available: Bool
        var connectors: [Connector]
        var id: String { bot }
    }

    var sources: [Source]
    var bots: [Bot]

    /// The words under a switch: what's read, then what reads it.
    static func usage(_ uses: [String]) -> String {
        uses.isEmpty ? "Nothing uses this yet" : "Used by " + ListFormatter.localizedString(byJoining: uses)
    }
}

extension HermesAPI {
    func watching() async throws -> Watching {
        var request = try bridgeRequest("/watching")
        request.timeoutInterval = 20
        return try JSONDecoder().decode(Watching.self, from: await send(request))
    }

    /// Sends only what changed: `sources` by id, `connectors` as "bot/name". The Mac answers with all of it.
    /// `readers` is source to bot to whether it may read that source for itself.
    func changeWatching(sources: [String: Bool] = [:], connectors: [String: Bool] = [:],
                        readers: [String: [String: Bool]] = [:]) async throws -> Watching {
        var request = try bridgeRequest("/watching")
        request.httpMethod = "POST"
        request.timeoutInterval = 20
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: ["sources": sources, "connectors": connectors, "readers": readers])
        return try JSONDecoder().decode(Watching.self, from: await send(request))
    }

    /// Health's lines by day and new Places events. The Mac keeps only a source that's on in Watching, and
    /// `withdrawn` takes back what this device sent for one it stopped sharing.
    /// Answers which of them are on in Watching.
    @discardableResult
    func sendDeviceData(health: [String]?, places: [String: Any]?, withdrawn: [String]) async throws -> [String] {
        var fields: [String: Any] = ["withdrawn": withdrawn]
        fields["health"] = health
        fields["places"] = places
        var request = try bridgeRequest("/device/data")
        request.httpMethod = "POST"
        request.timeoutInterval = 20
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: fields)
        let answer = try JSONSerialization.jsonObject(with: await send(request)) as? [String: Any]
        return answer?["on"] as? [String] ?? []
    }
}

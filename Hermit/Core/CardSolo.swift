import Foundation

/// A card button that runs on its own on the Mac: a short session of its bot just for that tap, apart from the
/// chat, so several taps run at once. The result settles on the card. See `ChatModel.runSolo`.
struct SoloJob: Codable, Equatable, Sendable {
    let id: String
    let card: String
    let label: String
    var status: String
    var result: String?
    var link: String?
    var needs_you: String?
    var problem: String?
    var tapped: Double?
    var settled: Double?

    /// Started on the phone but not yet answered by the Mac, or running there.
    var isRunning: Bool { status == "queued" || status == "working" }
    var isFailed: Bool { status == "failed" }
    var worked: Bool { status == "done" }
    var needsYou: String? { needs_you.flatMap { $0.isEmpty ? nil : $0 } }
    var openURL: URL? { link.flatMap { $0.hasPrefix("https://") ? URL(string: $0) : nil } }

    static func pending(card: String, label: String) -> SoloJob {
        SoloJob(id: "", card: card, label: label, status: "queued", tapped: Date().timeIntervalSince1970)
    }

    static func failed(card: String, label: String, problem: String) -> SoloJob {
        SoloJob(id: "", card: card, label: label, status: "failed", problem: problem, tapped: Date().timeIntervalSince1970)
    }

    /// The newest run for each card, from the Mac's list. A run replaces what a card shows only if it's the same
    /// run or a newer one, so an older failed run can't come back over a retry.
    static func merge(_ jobs: [SoloJob], into current: [String: SoloJob]) -> [String: SoloJob] {
        var merged = current
        for job in jobs {
            if let held = merged[job.card], held.id != job.id {
                // The phone's own placeholder gives way to the Mac's run of that tap, whose clock may differ a little.
                let slack = held.id.isEmpty ? 30.0 : 0
                if (job.tapped ?? 0) <= (held.tapped ?? 0) - slack { continue }
            }
            merged[job.card] = job
        }
        return merged
    }
}

extension HermesAPI {
    private struct SoloStart: Decodable { let job: SoloJob }
    private struct SoloList: Decodable { let jobs: [SoloJob] }

    /// Starts a tapped solo button. Nil when this Mac can't run it on its own (an older bridge, or not a solo
    /// button there), so the tap goes to the chat as before.
    func startSolo(session: String, card: String, label: String, inputs: [String: String], helper: Bool = false) async throws -> SoloJob? {
        var request = try bridgeRequest("/cards/solo")
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: [
            "bot": profile, "session": session, "card": card, "label": label, "inputs": inputs, "helper": helper])
        do {
            return try JSONDecoder().decode(SoloStart.self, from: await send(request)).job
        } catch let error as APIError where error.status == 404 {
            return nil
        }
    }

    func soloJobs(session: String) async throws -> [SoloJob] {
        let query = session.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? session
        return try JSONDecoder().decode(SoloList.self, from: await send(bridgeRequest("/cards/solo?session=" + query))).jobs
    }

    /// Got it, or Talk about this.
    func takeSolo(job: String, talk: Bool) async throws {
        var request = try bridgeRequest("/cards/solo/ack")
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: ["job": job, "how": talk ? "talk" : "ok"])
        _ = try await send(request)
    }
}

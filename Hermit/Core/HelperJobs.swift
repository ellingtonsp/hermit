import Foundation

/// Helpers a bot hands work to. Hermes logs each one live, and the bridge turns the log into plain steps.
struct HelperJobs: Decodable, Sendable {
    struct Job: Decodable, Identifiable, Hashable, Sendable {
        let id: String
        let started: Double
        let running: Bool
        let tasks: [Task]

        var startedAt: Date { Date(timeIntervalSince1970: started) }
        var goal: String { tasks.first?.goal ?? "A helper job" }
        /// The task to watch: the one still working, or the last one if all are done.
        var current: Task? { tasks.first(where: \.isRunning) ?? tasks.last }
        var finished: Int { tasks.filter { !$0.isRunning }.count }
        var stepCount: Int { tasks.reduce(0) { $0 + $1.steps } }

        /// "12 steps", and how far through a job with several parts.
        var progress: String {
            let steps = stepCount == 1 ? "1 step" : "\(stepCount) steps"
            return tasks.count > 1 ? "\(finished) of \(tasks.count) done · \(steps)" : steps
        }
        var status: String { running ? "running" : (tasks.first?.status ?? "completed") }
    }

    struct Task: Decodable, Hashable, Sendable {
        let goal: String
        let status: String
        let seconds: Double?
        let summary: String?
        let now: String?
        let steps: Int
        let timeline: [Step]?
        /// The tool behind `now`, for an icon. The helper's own latest words. How many snags it hit.
        var tool: String? = nil
        var said: String? = nil
        var problems: Int? = nil

        var isRunning: Bool { status == "running" }
    }

    struct Step: Decodable, Hashable, Sendable {
        let at: String
        let kind: String
        let text: String
        var tool: String? = nil

        var symbol: String {
            switch kind {
            case "note": "text.bubble"
            case "problem": "exclamationmark.triangle"
            default: tool.map { ActivityIcon.symbol(forTool: $0) } ?? "gearshape"
            }
        }
    }

    let jobs: [Job]

    /// The helper a `delegate_task` result started, if it says.
    static func dispatched(_ result: String) -> (id: String, goal: String)? {
        guard let data = result.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let id = json["delegation_id"] as? String else { return nil }
        let goal = (json["goals"] as? [String])?.first ?? "A helper job"
        return (id, goal)
    }

    private static let dismissedKey = "dismissedHelpers"

    /// Only helpers still working, minus any you've dismissed. Finished ones live in the chat's history.
    @MainActor
    static func visible(_ jobs: [Job]) -> [Job] {
        let dismissed = Set(UserDefaults.standard.stringArray(forKey: dismissedKey) ?? [])
        return jobs.filter { $0.running && !dismissed.contains($0.id) }
    }

    @MainActor
    static func dismiss(_ id: String) {
        let list = (UserDefaults.standard.stringArray(forKey: dismissedKey) ?? []).suffix(50) + [id]
        UserDefaults.standard.set(Array(list), forKey: dismissedKey)
    }

    /// A short version of a long goal: its first sentence, cut to fit a line.
    static func headline(_ goal: String) -> String {
        let first = goal.split(separator: ".", maxSplits: 1).first.map(String.init) ?? goal
        return first.count > 70 ? String(first.prefix(68)) + "…" : first
    }

    static func describe(_ status: String) -> String {
        switch status {
        case "running": "Working"
        case "completed": "Done"
        case "failed", "error": "Didn't finish"
        case "interrupted", "cancelled": "Stopped"
        default: status.capitalized
        }
    }
}

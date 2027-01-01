import Foundation

/// An update of the plugin someone asked for, as the bridge last saw it. It waits until nothing is running.
struct PluginUpdateRequest: Decodable, Equatable, Sendable {
    /// "waiting", "restarting", "done", "cancelled" or "failed".
    var stage: String?
    var since: Double?
    var why: String?
    /// The bots it's waiting for, whether it's waiting for work that names none, and what else is in the way. Nil on a device
    /// that may not ask for an update.
    var bots: [HermesRestart.Bot]?
    var more: Bool?
    var holding: String?

    var waiting: Bool { stage == "waiting" }
    var going: Bool { waiting || stage == "restarting" }

    /// How it's going, or how it went for a while after. Nil when there's nothing to say.
    func line(now: Date = .now, name: (HermesRestart.Bot) -> String) -> String? {
        let age = since.map { now.timeIntervalSince1970 - $0 } ?? .infinity
        switch stage {
        case "waiting":
            return "\(waitingFor(name: name)) Then your bots are away for about a minute."
        case "restarting":
            return "Updating. Your bots are away for about a minute."
        case "done" where age < (why == nil ? 15 * 60 : 24 * 3600):
            return why ?? "Updated"
        case "cancelled" where age < 15 * 60:
            return ["The update was cancelled.", why].compactMap { $0 }.joined(separator: " ")
        // Said for longer, since it may have given up long after anyone was looking.
        case "failed" where age < 24 * 3600:
            return why ?? "The plugin wasn't updated."
        default:
            return nil
        }
    }

    private func waitingFor(name: (HermesRestart.Bot) -> String) -> String {
        let names = HermesHealth.list((bots ?? []).map(name))
        if !names.isEmpty { return "Waiting for \(names) to finish." }
        switch holding {
        case "a call", "a terminal", "a live view": return "Waiting for \(holding ?? "") to end."
        case "a restart": return "Waiting for Hermes to restart."
        case "the download": return "Downloading the update."
        case nil: return more == true ? "Waiting for work to finish." : "Waiting for a quiet moment."
        default: return "Waiting for work to finish."
        }
    }
}

extension HermesAPI.BridgeUpdate {
    /// What's asked before updating. A bridge from before updates waited stops replies, so that one still says so.
    func confirmation(host: String) -> (title: String, button: String, detail: String) {
        waits == true
            ? ("Update the plugin when Hermes is idle?", "Update when idle",
               "It waits for your bots to finish, and for any call, terminal or live view to end. Then your bots and the Hermes dashboard on your \(host) restart, and are away for about a minute.")
            : ("Update and restart?", "Update and Restart",
               "Your bots and the Hermes dashboard on your \(host) restart, and are away for about a minute. Any reply in progress stops.")
    }
}

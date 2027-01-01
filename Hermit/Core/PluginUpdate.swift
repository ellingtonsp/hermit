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
            return "\(waitingFor(name: name)) Then your bots are away for a minute or two."
        case "restarting":
            return "Updating. Your bots are away for a minute or two."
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
    /// The line under the plugin's version in Settings. `progress` is how an update that was asked for is going or went.
    func detail(progress: String?, going: Bool, auto: Bool, host: String) -> String {
        // One that failed is only old news once the newest version is known to be running.
        if let progress, going || request?.stage == "done" || available || (latest == nil && request?.stage == "failed") { return progress }
        guard let latest else { return "Hermit couldn't check for a newer version" }
        guard available else { return "Up to date" }
        guard canUpdate else { return "Version \(latest) is available. Update it on the \(host)." }
        if auto, failed == true { return "Version \(latest) didn't install by itself. Tap Update to try again." }
        if auto { return "Version \(latest) installs when your bots are quiet" }
        return HomeNotices.needsPluginUpdate(self) ? "This version of Hermit needs \(latest)" : "Version \(latest) is available"
    }

    /// What's asked before updating. A bridge from before updates waited stops replies, so that one still says so.
    func confirmation(host: String) -> (title: String, button: String, detail: String) {
        waits == true
            ? ("Update the plugin when Hermes is idle?", "Update when idle",
               "It waits for your bots to finish, and for any call, terminal or live view to end. Then your bots and the Hermes dashboard on your \(host) restart, and are away for a minute or two.")
            : ("Update and restart?", "Update and Restart",
               "Your bots and the Hermes dashboard on your \(host) restart, and are away for a minute or two. Any reply in progress stops.")
    }
}

#if !targetEnvironment(macCatalyst)
import ActivityKit
import Foundation

/// A running turn on the Lock Screen and in the Dynamic Island. The bridge sends `ContentState`
/// as JSON over APNs, so its keys must match `live_state` in the bridge.
struct BotActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        enum Phase: String, Codable { case working, needs, done }


        var phase: Phase
        var status: String
        /// What's waiting on you, such as the command that needs approval. You answer in the notification.
        var detail: String?
        /// An SF Symbol for the current step, from `ActivityIcon`. Optional so older pushes still decode.
        var icon: String?
    }

    var profile: String
    var session: String
    var botName: String
    var colorHex: String
    var started: Date
}
#endif

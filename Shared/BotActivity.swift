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
        /// The site of the connector this step calls, such as notion.com, whose icon is shown when the app has it.
        var app: String?
        /// An approval's ID and turn, which Allow and Deny send back. Nil for a question, or something private.
        var prompt: String?
        var generation: Int?
        /// Icons of the steps before this one, oldest first. A connector's step is `app:<site>`.
        var trail: [String]?
        /// Why Allow or Deny didn't go through, shown over the buttons. Only the app sets it, and the Mac's next
        /// update clears it.
        var problem: String?
    }

    var profile: String
    var session: String
    var botName: String
    /// Empty when the Mac started the activity, since only the phone knows the bot's color.
    var colorHex: String
    var started: Date
}
#endif

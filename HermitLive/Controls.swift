import AppIntents
import SwiftUI
import WidgetKit

/// Which bot a control is for. With none picked it's the first by name.
struct PickBotIntent: ControlConfigurationIntent {
    static let title: LocalizedStringResource = "Bot"

    @Parameter(title: "Bot") var bot: WidgetBot?
}

/// Control Center, the Lock Screen's corners and the Action button: a bot's chat, already listening.
struct AskBotControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        AppIntentControlConfiguration(kind: "AskBot", intent: PickBotIntent.self) { pick in
            let bot = pick.bot ?? WidgetBot.all.first
            ControlWidgetButton(action: BotActionIntent(.dictate, profile: bot?.id ?? "")) {
                Label(bot.map { "Ask \($0.name)" } ?? "Ask a Bot", systemImage: "mic.fill")
            }
        }
        .displayName("Ask a Bot")
        .description("Opens a bot's chat, listening for what you want to say.")
    }
}

/// The same, for a phone call with the bot.
struct CallBotControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        AppIntentControlConfiguration(kind: "CallBot", intent: PickBotIntent.self) { pick in
            let bot = pick.bot ?? WidgetBot.all.first
            ControlWidgetButton(action: BotActionIntent(.call, profile: bot?.id ?? "")) {
                Label(bot.map { "Call \($0.name)" } ?? "Call a Bot", systemImage: "phone.fill")
            }
        }
        .displayName("Call a Bot")
        .description("Starts a call with a bot.")
    }
}

import Foundation

/// A chat to open, asked for from anywhere: a tapped notification, a card on a project's page, the call strip.
/// The bot, the session and the message travel together, so a session asked for with one bot can never be left
/// over for the next.
struct ChatOpening: Equatable {
    let profile: String
    /// The very chat, when a screen had one. Otherwise the profile's main one.
    var bot: Bot.ID?
    /// Nil opens the chat in whichever session it's showing.
    var session: String?
    /// Scrolled to once the chat has loaded.
    var message: String?
    /// Words that never reached the bot, put back in the composer.
    var draft: String?

    func bot(in bots: [Bot]) -> Bot? {
        bots.first { $0.id == bot } ?? bots.first { $0.profile == profile && $0.usesBotChat }
    }
}

extension AppStore {
    func openChat(_ bot: Bot, session: String? = nil, message: String? = nil) {
        pendingOpen = ChatOpening(profile: bot.profile, bot: bot.id, session: session, message: message)
    }

    /// The profile of the chat about to open. Setting it asks for that bot's main chat, as it is.
    var pendingProfile: String? {
        get { pendingOpen?.profile }
        set { pendingOpen = newValue.map { ChatOpening(profile: $0) } }
    }

    /// The chat about to open, once it's known. Setting it asks for that chat, as it is.
    var pendingChat: Bot? {
        get { pendingOpen?.bot(in: bots) }
        set { pendingOpen = newValue.map { ChatOpening(profile: $0.profile, bot: $0.id) } }
    }
}

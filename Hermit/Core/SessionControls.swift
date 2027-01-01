import Foundation

/// A Hermes slash command, as its catalog lists it.
struct SlashCommand: Decodable, Identifiable, Hashable, Sendable {
    let name: String
    let description: String
    /// False when the computer won't run it for this device. Missing from an older bridge, which runs any.
    var allowed: Bool?
    var id: String { name }

    struct List: Decodable, Sendable { let commands: [SlashCommand] }

    /// Commands that only make sense in the Hermes terminal, or that would end the chat the app is showing.
    nonisolated static let hidden: Set<String> = ["/redraw", "/quit", "/exit", "/clear", "/new", "/reset", "/copy", "/paste",
                                                  "/mouse", "/skin", "/theme", "/statusbar", "/voice", "/browser", "/restart"]

    /// The first few commands starting with what's typed so far, for the strip above the composer.
    nonisolated static func matches(_ typed: String, in commands: [SlashCommand], limit: Int = 6) -> [SlashCommand] {
        let prefix = typed.lowercased()
        guard prefix.hasPrefix("/"), !prefix.contains(" "), !prefix.contains("\n") else { return [] }
        return Array(commands.lazy.filter { !hidden.contains($0.name) && $0.allowed != false && $0.name.lowercased().hasPrefix(prefix) }.prefix(limit))
    }

    /// The command a message starts with, if it is one the catalog knows. One this device can't run still counts: sent
    /// to Hermes it comes back with the reason, where as a message the bot would only read it.
    nonisolated static func command(in text: String, known: [SlashCommand]) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("/"), !trimmed.contains("\n"),
              let name = trimmed.split(separator: " ").first.map(String.init),
              known.contains(where: { $0.name == name }), !hidden.contains(name) else { return nil }
        return trimmed
    }
}

/// What Hermes said back to a slash command.
struct SlashReply: Decodable, Sendable {
    var output: String? = nil
    var warning: String? = nil
    /// "send" means the command expands to a message for the bot, in `message`.
    var type: String? = nil
    var message: String? = nil
    var notice: String? = nil
}

/// A command's printed result, shown in a sheet.
struct CommandResult: Identifiable, Equatable {
    let id = UUID()
    let title: String
    let text: String
}

/// What is filling a chat's context window.
struct ContextBreakdown: Decodable, Sendable {
    struct Category: Decodable, Identifiable, Sendable {
        let label: String?
        let tokens: Int?
        var id: String { label ?? "" }
    }
    let max: Int?
    let percent: Int?
    let categories: [Category]
}

struct SessionEdit: Decodable, Sendable {
    var ok: Bool? = nil
    var effort: String? = nil
    /// Hermes wrote nothing and wants a yes first. Send `confirm` back to go ahead.
    var confirm_required: Bool? = nil
    var confirm: String? = nil
    var confirm_message: String? = nil
    var warning: String? = nil
}

struct LiveHelpers: Decodable, Sendable {
    struct Helper: Decodable, Sendable {
        let subagent_id: String?
        let delegation_id: String?
    }
    let helpers: [Helper]
}

struct HelperStopped: Decodable, Sendable { let found: Bool }

enum ThinkingEffort {
    /// Hermes's levels, with plain names. Nil is the bot's own setting.
    static let choices: [(value: String?, name: String)] = [
        (nil, "Bot's Default"), ("low", "Light"), ("medium", "Medium"), ("high", "Deep"), ("xhigh", "Deeper"), ("max", "Deepest"),
    ]
}

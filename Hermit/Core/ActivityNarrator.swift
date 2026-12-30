import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

/// Turns a raw agent step into one short human line, such as "Checking emails against Notion".
/// Runs on Apple's on-device model, so nothing extra leaves the phone and each line is free.
/// Without Apple Intelligence it stays on the plain phrases below.
@MainActor
final class ActivityNarrator {
    static let thinkingPhrases = [
        "Reading your message", "Thinking it through", "Getting oriented", "Working out the best way",
        "Pulling this together", "Taking a look", "Lining things up", "One moment",
    ]

    static func fallback(forTool tool: String?) -> String {
        let name = (tool ?? "").lowercased()
        let phrases: [(keys: [String], text: String)] = [
            (["skill_view"], "Brushing up on a skill"),
            (["skill_manage"], "Sharpening a skill"),
            (["memory"], "Making a note"),
            (["hermes_card"], "Putting that together"),
            (["gmail", "mail", "inbox"], "Checking your inbox"),
            (["calendar", "event"], "Looking at your calendar"),
            (["notion"], "Checking Notion"),
            (["slack"], "Checking Slack"),
            (["linear", "github"], "Checking your tickets"),
            (["drive", "docs", "sheets", "slides"], "Looking through your documents"),
            (["web_search", "web_extract", "x_search"], "Looking that up"),
            (["browser"], "Browsing"), (["hermit_phone"], "Using the phone"),
            (["memory", "session_search"], "Remembering"),
            (["message_agent", "delegate", "subagent"], "Asking a teammate"),
            (["image"], "Making an image"),
            (["read_file", "search_files", "write_file", "patch"], "Going through files"),
        ]
        return phrases.first { $0.keys.contains { name.contains($0) } }?.text ?? "Handling it"
    }

    /// Accepts only a short single line, so a rambling answer falls back to the plain phrase.
    nonisolated static func tidy(_ raw: String) -> String? {
        let line = raw.split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
        var text = line.trimmingCharacters(in: CharacterSet(charactersIn: " \"'“”.…"))
        guard !text.isEmpty, text.count <= 44, !text.contains("_") else { return nil }
        text = text.prefix(1).uppercased() + text.dropFirst()
        return text
    }

    func prepare() {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *), SystemLanguageModel.default.isAvailable {
            LanguageModelSession().prewarm()
        }
        #endif
    }

    func describe(request: String, tool: String, detail: String?, previous: [String]) async -> String? {
        #if canImport(FoundationModels)
        guard #available(iOS 26.0, *), SystemLanguageModel.default.isAvailable else { return nil }
        let session = LanguageModelSession(instructions: """
        You write one status line for a phone app while an assistant works. Reply with only a phrase of \
        3 to 6 words starting with an -ing verb, like "Checking emails against Notion" or "Comparing \
        tonight's flights". Describe the goal in everyday words. Never name tools, commands, code or files.
        """)
        let prompt = """
        The person asked: \(request.prefix(240))
        Steps so far: \(previous.suffix(3).joined(separator: ", "))
        Current step: \(tool) \((detail ?? "").prefix(240))
        """
        guard let response = try? await session.respond(to: prompt) else { return nil }
        return Self.tidy(response.content)
        #else
        return nil
        #endif
    }
}

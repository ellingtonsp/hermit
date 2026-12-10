import Foundation
import Observation
#if canImport(FoundationModels)
import FoundationModels
#endif

/// The inbox's second line, written for a glance: what a working bot is doing right now, and a short
/// summary of a reply too long to fit. Both come from Apple's on-device model, so nothing extra
/// leaves the phone. Without Apple Intelligence, rows show plain phrases and the reply itself.
@MainActor
@Observable
final class RowLines {
    /// By session: a short line for the step a bot is on, such as "Checking your inbox".
    private(set) var activity: [String: String] = [:]
    /// By bot: a one-line summary of its latest reply.
    private(set) var briefs: [UUID: String] = [:]

    @ObservationIgnored private var stepKeys: [String: String] = [:]
    @ObservationIgnored private var briefSources: [UUID: Int] = [:]
    @ObservationIgnored private let narrator = ActivityNarrator()
    @ObservationIgnored private var summarizing = false
    @ObservationIgnored private let defaults = UserDefaults.standard

    private struct SavedBrief: Codable { let source: Int; let text: String }

    init() {
        if let data = defaults.data(forKey: "replyBriefs"),
           let saved = try? JSONDecoder().decode([UUID: SavedBrief].self, from: data) {
            briefs = saved.mapValues(\.text)
            briefSources = saved.mapValues(\.source)
        }
    }

    /// Replies shorter than this already fit on the row, so they're shown as written.
    nonisolated static let fitsOnRow = 46

    // MARK: Activity

    func updateActivity(_ states: [InboxState]) {
        for state in states {
            guard state.working, let tool = state.tool, !tool.isEmpty else {
                // Only when there's something to clear: even setting nil to nil wakes every row.
                if activity[state.session] != nil { activity[state.session] = nil }
                stepKeys[state.session] = nil
                continue
            }
            let key = tool + "\u{1}" + (state.detail ?? "")
            guard stepKeys[state.session] != key else { continue }
            stepKeys[state.session] = key
            activity[state.session] = ActivityNarrator.fallback(forTool: tool)
            let session = state.session
            Task {
                guard let line = await narrator.describe(request: "", tool: tool, detail: state.detail, previous: []),
                      stepKeys[session] == key else { return }
                activity[session] = line
            }
        }
    }

    // MARK: Reply summaries

    /// The summary to show for a bot, if its current reply has one.
    func brief(for bot: UUID, preview: String) -> String? {
        briefSources[bot] == Self.source(preview) ? briefs[bot] : nil
    }

    /// Summarizes new long replies one at a time, so the model never runs several at once.
    func summarize(_ replies: [(bot: UUID, text: String)]) {
        let pending = replies.filter { Self.needsBrief($0.text) && briefSources[$0.bot] != Self.source($0.text) }
        guard !pending.isEmpty, !summarizing, Self.modelAvailable else { return }
        summarizing = true
        Task {
            defer { summarizing = false }
            for reply in pending {
                guard let text = await Self.summary(of: reply.text) else { continue }
                briefs[reply.bot] = text
                briefSources[reply.bot] = Self.source(reply.text)
            }
            save()
        }
    }

    func reset() {
        activity = [:]
        briefs = [:]
        briefSources = [:]
        stepKeys = [:]
        defaults.removeObject(forKey: "replyBriefs")
    }

    nonisolated static func needsBrief(_ text: String) -> Bool {
        plain(text).count > fitsOnRow
    }

    /// Markdown symbols and line breaks out, so a reply reads as one plain line.
    nonisolated static func plain(_ text: String) -> String {
        text.replacing(/```[\s\S]*?```/, with: " ")
            .replacing(/[*_`#>|]/, with: "")
            .replacing(/\s+/, with: " ")
            .trimmingCharacters(in: .whitespaces)
    }

    /// Accepts one short line, with any quotes or markdown the model added taken off.
    nonisolated static func tidy(_ raw: String) -> String? {
        let line = plain(raw.split(whereSeparator: \.isNewline).first.map(String.init) ?? "")
            .trimmingCharacters(in: CharacterSet(charactersIn: " \"'“”"))
            .replacing(/^(Summary|TL;DR):\s*/.ignoresCase(), with: "")
        guard !line.isEmpty, line.count <= 80 else { return nil }
        return line.prefix(1).uppercased() + line.dropFirst()
    }

    private nonisolated static func source(_ text: String) -> Int {
        // A stable hash, unlike String.hashValue, so saved summaries still match after a relaunch.
        text.utf8.reduce(5381) { ($0 &* 33) &+ Int($1) }
    }

    private func save() {
        var saved: [UUID: SavedBrief] = [:]
        for (bot, text) in briefs { if let source = briefSources[bot] { saved[bot] = SavedBrief(source: source, text: text) } }
        defaults.set(try? JSONEncoder().encode(saved), forKey: "replyBriefs")
    }

    private static var modelAvailable: Bool {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) { return SystemLanguageModel.default.isAvailable }
        #endif
        return false
    }

    private static func summary(of reply: String) async -> String? {
        #if canImport(FoundationModels)
        guard #available(iOS 26.0, *), SystemLanguageModel.default.isAvailable else { return nil }
        let session = LanguageModelSession(instructions: """
        You write the preview line for a chat list. Summarize the assistant's message in one plain line \
        of at most 8 words. Lead with the outcome or the key fact, keep names and numbers, and skip \
        greetings. No markdown, no quotes, no ending period.
        """)
        guard let response = try? await session.respond(to: String(plain(reply).prefix(1500))) else { return nil }
        return tidy(response.content)
        #else
        return nil
        #endif
    }
}

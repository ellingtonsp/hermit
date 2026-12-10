import Foundation

/// What a bot remembers: notes about its work, and what it knows about you.
struct BotMemory: Decodable, Sendable {
    struct File: Decodable, Sendable {
        let entries: [String]
        let chars: Int
        let limit: Int

        var fraction: Double { limit > 0 ? Double(chars) / Double(limit) : 0 }
    }

    let memory: File
    let user: File
}

/// Hermes' achievements, from its bundled plugin.
struct AchievementList: Decodable, Sendable {
    struct Achievement: Decodable, Identifiable, Hashable, Sendable {
        let id: String
        let name: String?
        let description: String?
        let category: String?
        let tier: String?
        let unlocked: Bool?
        let unlockedAt: Double?
        let progressPct: Double?
        let nextTier: String?
        let state: String?

        enum CodingKeys: String, CodingKey {
            case id, name, description, category, tier, unlocked, state
            case unlockedAt = "unlocked_at"
            case progressPct = "progress_pct"
            case nextTier = "next_tier"
        }

        var isSecret: Bool { state == "secret" }
    }

    let achievements: [Achievement]
    let unlockedCount: Int?
    let totalCount: Int?

    enum CodingKeys: String, CodingKey {
        case achievements
        case unlockedCount = "unlocked_count"
        case totalCount = "total_count"
    }

    /// What you've earned that this phone hasn't celebrated yet. The first look only remembers, so
    /// months of old badges don't all pop at once.
    @MainActor
    func newUnlocks() -> [Achievement] {
        // A demo's badges aren't yours, so they're neither celebrated nor remembered.
        guard !AppStore.shared.isDemo else { return [] }
        let key = "seenAchievements"
        let earned = achievements.filter { $0.unlocked == true }
        let marks = earned.map { "\($0.id):\($0.tier ?? "")" }
        guard let seen = UserDefaults.standard.stringArray(forKey: key) else {
            UserDefaults.standard.set(marks, forKey: key)
            return []
        }
        UserDefaults.standard.set(Array(Set(seen).union(marks)), forKey: key)
        return zip(earned, marks).filter { !seen.contains($0.1) }.map(\.0)
    }
}

/// The last 30 days of a bot's learning, for its profile.
struct BotGrowth: Decodable, Sendable {
    struct Event: Decodable, Hashable, Sendable {
        let kind: String
        let name: String
        let at: Double
    }

    struct Skill: Decodable, Hashable, Sendable {
        let name: String
        let uses: Int
    }

    struct Memory: Decodable, Sendable {
        let percent: Int
        let entries: Int?
    }

    let events: [Event]
    let topSkills: [Skill]
    let memory: Memory?

    enum CodingKeys: String, CodingKey {
        case events, memory
        case topSkills = "top_skills"
    }
}

/// How a bot gets better: the skills it reaches for, the ones it writes or sharpens, and what it remembers.
/// Shown in the chat as a quiet line, never a bubble.
struct Growth: Equatable, Sendable {
    enum Kind: String, Sendable { case used, learned, improved, remembered, routine }

    var kind: Kind
    var names: [String]

    var text: String {
        let list = names.map(Self.readable).joined(separator: ", ")
        switch kind {
        case .used: return names.count == 1 ? "Used the \(list) skill" : "Used skills: \(list)"
        case .learned: return "Learned a new skill: \(list)"
        case .improved: return "Improved the \(list) skill"
        case .remembered: return names.count > 1 ? "Saved \(names.count) things to memory" : "Saved to memory"
        case .routine: return "Updated the \(names.first ?? "") routine"
        }
    }

    var symbol: String {
        switch kind {
        case .used: "book.closed"
        case .learned: "sparkles"
        case .improved: "wand.and.stars"
        case .remembered: "brain"
        case .routine: "clock.arrow.2.circlepath"
        }
    }

    /// `family-briefings` reads as "family briefings".
    static func readable(_ name: String) -> String {
        guard name.contains("-") || name.contains("_") || name.contains("/") else { return name }
        return String(name.split(separator: "/").last ?? Substring(name))
            .replacingOccurrences(of: "-", with: " ").replacingOccurrences(of: "_", with: " ")
    }

    /// What a tool's result says about learning. Anything else, or a failure, says nothing.
    static func notes(tool: String?, result: String) -> [Growth] {
        guard let tool, let data = result.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              json["success"] as? Bool != false else { return [] }
        switch tool {
        case "skill_view":
            return (json["name"] as? String).map { [Growth(kind: .used, names: [$0])] } ?? []
        case "skill_manage":
            return (json["results"] as? [[String: Any]] ?? []).compactMap { change in
                guard change["success"] as? Bool == true, let name = change["name"] as? String else { return nil }
                switch change["action"] as? String {
                case "create": return Growth(kind: .learned, names: [name])
                case "patch", "edit", "update", "write_file": return Growth(kind: .improved, names: [name])
                default: return nil
                }
            }
        case "memory":
            return [Growth(kind: .remembered, names: ["memory"])]
        case "cronjob_manage":
            // One job in the result means it was created or changed. Listing returns several.
            return ((json["job"] as? [String: Any])?["name"] as? String).map { [Growth(kind: .routine, names: [$0])] } ?? []
        default:
            return []
        }
    }

    /// Runs of the same kind read as one line, such as "Used skills: imessage, calendar".
    static func append(_ note: Growth, id: String, to lines: inout [ChatLine]) {
        if let last = lines.last, case .growth(let same) = last.kind, same == note, note.kind == .routine { return }
        if let last = lines.last, case .growth(var previous) = last.kind, previous.kind == note.kind,
           note.kind == .used || note.kind == .remembered {
            if note.kind == .remembered { previous.names.append("memory") }
            else if !previous.names.contains(note.names[0]) { previous.names += note.names }
            lines[lines.count - 1] = ChatLine(id: last.id, kind: .growth(previous))
            return
        }
        lines.append(ChatLine(id: "\(id)-growth-\(lines.count)", kind: .growth(note)))
    }
}

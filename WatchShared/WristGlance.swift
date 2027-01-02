import Foundation

/// What a watch face shows from the last check: a number only while it's recent, and a dash once nobody can say.
struct WristGlance: Equatable, Sendable {
    enum Mark: Equatable, Sendable { case count(Int), unknown, locked }

    var mark: Mark
    /// The first thing waiting. No request words, since the copy it's read from has none.
    var first: WristSummary.Need?

    /// How long a check may stand on a watch face.
    static let lasts: TimeInterval = 15 * 60

    /// `failed` is when a check last didn't work.
    init(_ summary: WristSummary?, failed: Date? = nil, now: Date) {
        mark = .unknown
        guard let summary else { return }
        if summary.state == .locked { mark = .locked }
        guard summary.state == .ready, let checked = summary.checked, now.timeIntervalSince(checked) < Self.lasts,
              checked.timeIntervalSince(now) < 60 else { return }
        // Nothing found in a check that missed a bot isn't nothing.
        if summary.count == 0, summary.missed > 0 { return }
        // Nor is nothing found before one that failed.
        if summary.count == 0, let failed, failed > checked { return }
        mark = .count(summary.count)
        first = summary.needs.first
    }

    var words: String {
        switch mark {
        case .count(0): "You're caught up"
        case .count(1): "1 needs you"
        case .count(let count): "\(count) need you"
        case .unknown: "Open Hermit to check"
        case .locked: "Hermit is locked"
        }
    }

    // MARK: - The copy the watch face reads

    /// Shared by the watch app and its widget, and named after the app they came with.
    private static var store: UserDefaults? {
        (Bundle.main.bundleIdentifier?.components(separatedBy: ".watchkitapp").first).flatMap { UserDefaults(suiteName: "group.\($0)") }
    }

    static func save(_ summary: WristSummary) { store?.set(try? JSONEncoder().encode(summary.kept), forKey: "summary") }

    static func saveFailure(at date: Date = .now) { store?.set(date, forKey: "failed") }

    /// What a watch face shows at `now`, from what's saved.
    static func current(_ now: Date) -> WristGlance { WristGlance(saved(), failed: store?.object(forKey: "failed") as? Date, now: now) }

    static func saved() -> WristSummary? {
        store?.data(forKey: "summary").flatMap { try? JSONDecoder().decode(WristSummary.self, from: $0) }
    }
}

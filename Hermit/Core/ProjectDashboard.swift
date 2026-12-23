import Foundation

/// The part of a project's page that fits what it is: parts to tick off, a number moving toward a goal, a trip in
/// order, or a few figures. The Mac keeps only what its evidence shows.
struct ProjectDashboard: Decodable, Sendable, Hashable {
    typealias Evidence = SubjectPage.Brief.Evidence

    /// "checklist", "trend", "itinerary" or "figures".
    let kind: String
    var parts: [Part]?
    var legs: [Leg]?
    var figures: [Figure]?
    /// For a trend: what's measured, in what, toward what, and each day's value, oldest first.
    var label: String?
    var unit: String?
    var goal: Double?
    var points: [Point]?
    var week: Week?
    var budget: Budget?

    struct Part: Decodable, Sendable, Hashable {
        let text: String
        /// "done", "open", or "you" when it's waiting on the owner.
        let state: String
        var note: String?
        let evidence: [Evidence]
        var isDone: Bool { state == "done" }
    }

    struct Leg: Decodable, Sendable, Hashable {
        /// Days, as YYYY-MM-DD.
        let when: String
        var until: String?
        let text: String
        /// "flight", "train", "drive", "stay" or "event".
        let type: String
        /// "booked", "held" or "open".
        let state: String
        var note: String?
        let evidence: [Evidence]

        var symbol: String {
            switch type {
            case "flight": "airplane"
            case "train": "tram.fill"
            case "drive": "car.fill"
            case "stay": "bed.double.fill"
            default: "calendar"
            }
        }

        var status: String { state == "booked" ? "Booked" : state == "held" ? "On hold" : "To plan" }

        /// "Sat, Apr 10", or "Apr 11 – 14" for one that lasts.
        var days: String {
            guard let start = ProjectDashboard.day(when) else { return when }
            guard let until, let end = ProjectDashboard.day(until) else {
                return start.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
            }
            return (start..<end).formatted(.interval.month(.abbreviated).day())
        }
    }

    struct Figure: Decodable, Sendable, Hashable {
        let label: String
        let value: String
        let evidence: [Evidence]
    }

    struct Point: Decodable, Sendable, Hashable {
        let date: String
        let value: Double
        let evidence: [Evidence]
    }

    struct Week: Decodable, Sendable, Hashable {
        let label: String
        var target: Double?
        let done: [String]
        let planned: [String]

        enum Day: Equatable { case done, planned, off }

        /// This week's seven days in the calendar's own order, each with its short name.
        func days(now: Date = .now, calendar: Calendar = .current) -> [(name: String, day: Day)] {
            guard let start = calendar.dateInterval(of: .weekOfYear, for: now)?.start else { return [] }
            return (0..<7).compactMap { offset in
                guard let date = calendar.date(byAdding: .day, value: offset, to: start) else { return nil }
                let written = SubjectPage.Source.Field.written(date, calendar: calendar)
                let name = calendar.veryShortWeekdaySymbols[calendar.component(.weekday, from: date) - 1]
                return (name, done.contains(written) ? .done : planned.contains(written) ? .planned : .off)
            }
        }

        /// "1 of 3 sessions", or "1 session" with no target.
        func words(now: Date = .now, calendar: Calendar = .current) -> String {
            let count = days(now: now, calendar: calendar).filter { $0.day == .done }.count
            guard let target else { return "\(count) \(label)" }
            return "\(count) of \(ProjectDashboard.written(target)) \(label)"
        }
    }

    struct Budget: Decodable, Sendable, Hashable {
        let label: String
        let unit: String
        let amount: Double
        let of: Double
        var share: Double { of > 0 ? min(max(amount / of, 0), 1) : 0 }
        func written(_ value: Double) -> String { ProjectDashboard.written(value, unit: unit) }
    }

    static func day(_ text: String) -> Date? { ProjectList.Project.Due(date: text).day }

    /// 3,140 or 131.5, with a currency before it and any other unit after: "$3,140", "152°", "81 kg".
    static func written(_ value: Double, unit: String = "") -> String {
        let number = value.formatted(.number.precision(.fractionLength(0...2)))
        if ["$", "€", "£", "¥"].contains(unit) { return unit + number }
        return unit.isEmpty || ["°", "%"].contains(unit) ? number + unit : "\(number) \(unit)"
    }

    /// The large line, and what it says beneath. A deadline leads a checklist, a start leads a trip.
    struct Headline: Equatable {
        let text: String
        let detail: String
        var late = false
    }

    func headline(due: ProjectList.Project.Due?, now: Date = .now, calendar: Calendar = .current) -> Headline? {
        func count(_ days: Int) -> String { days == 0 ? "Today" : days == 1 ? "1 day" : "\(days) days" }
        switch kind {
        case "checklist":
            if let due, let days = due.days(from: now, calendar: calendar), let day = due.day {
                let date = "Due \(day.formatted(.dateTime.weekday(.wide).month(.wide).day()))"
                return days < 0 ? Headline(text: "\(count(-days)) late", detail: date, late: true) : Headline(text: count(days), detail: date)
            }
            return progress.map { Headline(text: $0, detail: "parts done") }
        case "itinerary":
            guard let first = legs?.first, let start = Self.day(first.when),
                  let last = legs?.map({ $0.until ?? $0.when }).max(), let end = Self.day(last) else { return nil }
            let today = calendar.startOfDay(for: now)
            let away = calendar.dateComponents([.day], from: today, to: start).day ?? 0
            let long = (calendar.dateComponents([.day], from: start, to: end).day ?? 0) + 1
            let dates = end > start ? (start..<end).formatted(.interval.month(.wide).day())
                : start.formatted(.dateTime.weekday(.wide).month(.wide).day())
            if away > 0 { return Headline(text: count(away), detail: dates) }
            if today <= end { return Headline(text: long == 1 ? "Today" : "Day \(1 - away) of \(long)", detail: dates) }
            return Headline(text: "Over", detail: dates)
        case "trend":
            guard let latest = points?.last else { return nil }
            return Headline(text: Self.written(latest.value, unit: unit ?? ""), detail: Self.capitalized(label ?? ""))
        case "figures":
            return figures?.first.map { Headline(text: $0.value, detail: Self.capitalized($0.label)) }
        default:
            return nil
        }
    }

    /// "3 of 6" parts done.
    var progress: String? {
        guard let parts, !parts.isEmpty else { return nil }
        return "\(parts.filter(\.isDone).count) of \(parts.count)"
    }

    /// What's still open first, the owner's own ahead of the rest, and done last.
    var ordered: [Part] {
        let parts = parts ?? []
        return parts.filter { $0.state == "you" } + parts.filter { $0.state != "you" && !$0.isDone } + parts.filter(\.isDone)
    }

    /// The last point is one the owner put in here, so it can be taken back.
    var lastIsLogged: Bool { points?.last?.evidence.first?.title == "You logged it" }

    static func capitalized(_ text: String) -> String { text.prefix(1).uppercased() + text.dropFirst() }

    /// Whether this version of the app can draw it, with enough to show.
    var isDrawable: Bool {
        switch kind {
        case "checklist": parts?.isEmpty == false
        case "trend": points?.isEmpty == false
        case "itinerary": legs?.isEmpty == false
        case "figures": figures?.isEmpty == false
        default: false
        }
    }

    /// The kind someone chose, to name it while it's worked out: "a checklist". Nil for whatever fits, or none.
    static func asked(_ choice: String?) -> String? {
        ["checklist": "a checklist", "trend": "a trend", "itinerary": "an itinerary", "figures": "figures"][choice ?? ""]
    }

    /// The kinds a person can choose, in the order they're offered.
    static let choices: [(id: String, name: String, symbol: String)] = [
        ("auto", "Whatever fits", "wand.and.stars"), ("checklist", "Checklist", "checklist"),
        ("trend", "Trend", "chart.line.uptrend.xyaxis"), ("itinerary", "Itinerary", "map"),
        ("figures", "Figures", "number"), ("none", "None", "eye.slash"),
    ]
}

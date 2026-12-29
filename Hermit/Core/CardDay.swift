import Foundation

/// The day a card is for, as the Mac sends it: YYYY-MM-DD, a day and not a moment, so it's the same day in any
/// time zone.
enum CardDay {
    static func date(_ day: String, calendar: Calendar = .current) -> Date? {
        let parts = day.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3, day.count == 10 else { return nil }
        let wanted = DateComponents(year: parts[0], month: parts[1], day: parts[2])
        guard let date = gregorian(calendar).date(from: wanted),
              gregorian(calendar).dateComponents([.year, .month, .day], from: date) == wanted else { return nil }
        return date
    }

    static func string(_ date: Date, calendar: Calendar = .current) -> String {
        let parts = gregorian(calendar).dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    /// "Today", "Tomorrow", "Mon, Jan 4", with the year when it isn't this one or the next few months.
    static func name(_ day: String, now: Date = .now, calendar: Calendar = .current) -> String {
        guard let date = date(day, calendar: calendar), let days = away(day, now: now, calendar: calendar) else { return day }
        switch days {
        case 0: return "Today"
        case 1: return "Tomorrow"
        case -1: return "Yesterday"
        default:
            var style = Date.FormatStyle(calendar: calendar, timeZone: calendar.timeZone).weekday(.abbreviated).month(.abbreviated).day()
            if abs(days) > 180 { style = style.year() }
            return date.formatted(style)
        }
    }

    /// What a waiting card says about its day: "Due today", "Due Mon, Jan 4", "Overdue, was due Yesterday".
    static func due(_ day: String, now: Date = .now, calendar: Calendar = .current) -> String {
        guard let days = away(day, now: now, calendar: calendar) else { return "" }
        let name = name(day, now: now, calendar: calendar)
        if days < 0 { return "Overdue since \(days == -1 ? "yesterday" : name)" }
        return "Due \(days < 2 ? name.lowercased() : name)"
    }

    static func isPast(_ day: String, now: Date = .now, calendar: Calendar = .current) -> Bool {
        (away(day, now: now, calendar: calendar) ?? 0) < 0
    }

    /// Days a card can be put off to with one tap: tomorrow, then the next Monday that isn't tomorrow.
    static func suggestions(now: Date = .now, calendar: Calendar = .current) -> [(label: String, day: String)] {
        let calendar = gregorian(calendar)
        let today = calendar.startOfDay(for: now)
        guard let tomorrow = calendar.date(byAdding: .day, value: 1, to: today),
              let monday = calendar.nextDate(after: tomorrow, matching: DateComponents(weekday: 2), matchingPolicy: .nextTime)
        else { return [] }
        return [("Tomorrow", string(tomorrow, calendar: calendar)),
                (name(string(monday, calendar: calendar), now: now, calendar: calendar), string(monday, calendar: calendar))]
    }

    private static func away(_ day: String, now: Date, calendar: Calendar) -> Int? {
        guard let date = date(day, calendar: calendar) else { return nil }
        let calendar = gregorian(calendar)
        return calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: date)).day
    }

    /// The Mac's days are Gregorian whatever calendar the phone shows.
    private static func gregorian(_ calendar: Calendar) -> Calendar {
        var same = Calendar(identifier: .gregorian)
        same.timeZone = calendar.timeZone
        return same
    }
}

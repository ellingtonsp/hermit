import Foundation

/// When a routine runs, in words people use and in the cron line Hermes stores.
///
/// Hermes keeps a schedule as five cron fields, such as `0 18 * * 0`. Nobody should have to read that,
/// so the common shapes are described ("Sundays at 6:00 PM") and edited with pickers. Anything else is
/// shown as it is and edited as text.
enum RoutineSchedule: Equatable, Sendable {
    case minutes(Int)
    case hours(Int)
    case daily(hour: Int, minute: Int)
    case weekdays(hour: Int, minute: Int)
    /// Days as cron numbers them, 0 for Sunday through 6 for Saturday.
    case weekly(days: Set<Int>, hour: Int, minute: Int)
    case monthly(day: Int, hour: Int, minute: Int)
    case custom(String)

    // MARK: Reading a cron line

    /// The schedule a cron line stands for, when it's one of the shapes the pickers can make.
    static func parse(_ text: String) -> RoutineSchedule {
        let fields = text.split(separator: " ").map(String.init)
        guard fields.count == 5 else { return .custom(text) }
        let (minute, hour, day, month, weekday) = (fields[0], fields[1], fields[2], fields[3], fields[4])
        guard month == "*" else { return .custom(text) }
        if day == "*", weekday == "*" {
            if hour == "*", let step = step(minute), (1...59).contains(step) { return .minutes(step) }
            if minute == "0", hour == "*" { return .hours(1) }
            if minute == "0", let step = step(hour), (1...23).contains(step) { return .hours(step) }
        }
        guard let m = Int(minute), let h = Int(hour), (0...59).contains(m), (0...23).contains(h) else { return .custom(text) }
        if day == "*" {
            if weekday == "*" { return .daily(hour: h, minute: m) }
            if weekday == "1-5" { return .weekdays(hour: h, minute: m) }
            if let days = days(weekday) { return .weekly(days: days, hour: h, minute: m) }
        } else if weekday == "*", let d = Int(day), (1...31).contains(d) {
            return .monthly(day: d, hour: h, minute: m)
        }
        return .custom(text)
    }

    private static func step(_ field: String) -> Int? {
        field.hasPrefix("*/") ? Int(field.dropFirst(2)) : nil
    }

    /// A weekday field as a set: `1,3,5`, `1-5`, `sat`, `0`. Seven is Sunday too.
    private static func days(_ field: String) -> Set<Int>? {
        let names = ["sun": 0, "mon": 1, "tue": 2, "wed": 3, "thu": 4, "fri": 5, "sat": 6]
        func number(_ part: Substring) -> Int? {
            if let value = Int(part) { return (0...7).contains(value) ? value % 7 : nil }
            return names[part.lowercased()]
        }
        var found = Set<Int>()
        for part in field.split(separator: ",") {
            let ends = part.split(separator: "-")
            if ends.count == 2, let low = number(ends[0]), let high = number(ends[1]), low <= high {
                found.formUnion(low...high)
            } else if ends.count == 1, let value = number(ends[0]) {
                found.insert(value)
            } else {
                return nil
            }
        }
        return found.isEmpty ? nil : found
    }

    // MARK: Writing one

    /// What to send Hermes. A custom schedule goes as typed, since Hermes also reads phrases like "every 2h".
    var cron: String {
        switch self {
        case .minutes(let count): "*/\(count) * * * *"
        case .hours(let count): count == 1 ? "0 * * * *" : "0 */\(count) * * *"
        case .daily(let hour, let minute): "\(minute) \(hour) * * *"
        case .weekdays(let hour, let minute): "\(minute) \(hour) * * 1-5"
        case .weekly(let days, let hour, let minute): "\(minute) \(hour) * * \(days.sorted().map(String.init).joined(separator: ","))"
        case .monthly(let day, let hour, let minute): "\(minute) \(hour) \(day) * *"
        case .custom(let text): text.trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }

    // MARK: Saying it

    var description: String {
        switch self {
        case .minutes(let count): count == 1 ? "Every minute" : "Every \(count) minutes"
        case .hours(let count): count == 1 ? "Every hour" : "Every \(count) hours"
        case .daily(let hour, let minute): "Daily at \(Self.time(hour, minute))"
        case .weekdays(let hour, let minute): "Weekdays at \(Self.time(hour, minute))"
        case .weekly(let days, let hour, let minute): "\(Self.name(days)) at \(Self.time(hour, minute))"
        case .monthly(let day, let hour, let minute): "Monthly on the \(Self.ordinal(day)) at \(Self.time(hour, minute))"
        case .custom(let text): Self.describeUnusual(text) ?? text
        }
    }

    /// A stored schedule in words: Hermes's cron line when it has one, a repeat interval, or a single date.
    static func describe(kind: String?, expr: String?, minutes: Int?, runAt: String?, display: String?) -> String? {
        if let expr, !expr.isEmpty { return parse(expr).description }
        if kind == "interval", let minutes, minutes > 0 {
            if minutes % 1440 == 0 { return minutes == 1440 ? "Every day" : "Every \(minutes / 1440) days" }
            if minutes % 60 == 0 { return minutes == 60 ? "Every hour" : "Every \(minutes / 60) hours" }
            return "Every \(minutes) minutes"
        }
        if kind == "once", let runAt, let date = date(runAt) {
            return "Once, \(date.formatted(date: .abbreviated, time: .shortened))"
        }
        guard let display, !display.isEmpty else { return nil }
        return parse(display).description
    }

    /// Shapes the pickers don't make but Hermes users write often: a repeat inside working hours.
    private static func describeUnusual(_ text: String) -> String? {
        let fields = text.split(separator: " ").map(String.init)
        guard fields.count == 5, fields[2] == "*", fields[3] == "*" else { return nil }
        let (minute, hour, weekday) = (fields[0], fields[1], fields[4])
        var rhythm: String?
        var subHourly = true
        if let count = step(minute) {
            rhythm = count == 1 ? "Every minute" : "Every \(count) minutes"
        } else if minute == "0" {
            rhythm = "Every hour"
            subHourly = false
        } else {
            // "0,30" is every half hour, "0,15,30,45" every quarter.
            let marks = minute.split(separator: ",").compactMap { Int($0) }
            if marks.count > 1, marks.count == minute.split(separator: ",").count, marks.first == 0, 60 % marks.count == 0,
               marks == Array(stride(from: 0, to: 60, by: 60 / marks.count)) {
                rhythm = "Every \(60 / marks.count) minutes"
            }
        }
        guard var words = rhythm else { return nil }
        if hour != "*" {
            let ends = hour.split(separator: "-").compactMap { Int($0) }
            guard ends.count == 2, hour.split(separator: "-").count == 2, (0...23).contains(ends[0]), (ends[0]...23).contains(ends[1]) else { return nil }
            // A repeat within the hour keeps going until the hour's end, so "7-20" runs until nearly 9 PM.
            let last = subHourly ? (ends[1] + 1) % 24 : ends[1]
            words += ", \(time(ends[0], 0)) to \(time(last, 0))"
        }
        if weekday == "1-5" {
            words += ", on weekdays"
        } else if weekday != "*" {
            guard let days = days(weekday) else { return nil }
            words += ", on \(name(days))"
        }
        return words
    }

    static func time(_ hour: Int, _ minute: Int) -> String {
        var parts = DateComponents()
        parts.hour = hour
        parts.minute = minute
        let date = Calendar.current.date(from: parts) ?? .now
        return date.formatted(date: .omitted, time: .shortened)
    }

    private static let dayNames = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"]

    /// "Mondays", "Weekends", or "Mon, Wed and Fri".
    static func name(_ days: Set<Int>) -> String {
        let sorted = days.sorted()
        if sorted == [0, 6] { return "Weekends" }
        if sorted == [1, 2, 3, 4, 5] { return "Weekdays" }
        if sorted.count == 7 { return "Daily" }
        if sorted.count == 1 { return dayNames[sorted[0]] + "s" }
        let short = sorted.map { String(dayNames[$0].prefix(3)) }
        return short.dropLast().joined(separator: ", ") + " and " + (short.last ?? "")
    }

    static func ordinal(_ day: Int) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .ordinal
        return formatter.string(from: NSNumber(value: day)) ?? "\(day)"
    }

    static func date(_ text: String) -> Date? {
        let plain = ISO8601DateFormatter()
        if let date = plain.date(from: text) { return date }
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return fractional.date(from: text)
    }

    /// "Today at 6:00 PM", "Tomorrow at 7:00 AM", "Sunday at 6:00 PM", then a date further out.
    static func upcoming(_ date: Date, now: Date = .now, calendar: Calendar = .current) -> String {
        let time = date.formatted(date: .omitted, time: .shortened)
        if calendar.isDate(date, inSameDayAs: now) { return "Today at \(time)" }
        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: now), calendar.isDate(date, inSameDayAs: tomorrow) {
            return "Tomorrow at \(time)"
        }
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: date)).day ?? 0
        if (2...6).contains(days) { return "\(date.formatted(.dateTime.weekday(.wide))) at \(time)" }
        return "\(date.formatted(.dateTime.month(.abbreviated).day())) at \(time)"
    }
}

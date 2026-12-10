import EventKit
import Foundation

/// Adds events and reminders from cards to the phone's own Calendar and Reminders, which sync through iCloud.
/// Each card remembers what it added, so adding never happens twice.
@MainActor
final class AppleItems {
    static let shared = AppleItems()
    private let store = EKEventStore()

    enum Failure: LocalizedError {
        case denied(String)
        case invalid

        var errorDescription: String? {
            switch self {
            case .denied(let app): "Hermit doesn't have access to \(app). Turn it on in iOS Settings → Hermit."
            case .invalid: "This card's date couldn't be read."
            }
        }
    }

    // MARK: Which calendar or list

    enum Kind: String { case event, reminder }

    nonisolated static func entity(_ kind: Kind) -> EKEntityType { kind == .event ? .event : .reminder }

    func hasAccess(_ kind: Kind) -> Bool { EKEventStore.authorizationStatus(for: Self.entity(kind)) == .fullAccess }

    func requestAccess(_ kind: Kind) async -> Bool {
        if hasAccess(kind) { return true }
        let granted = kind == .event ? try? await store.requestFullAccessToEvents()
                                     : try? await store.requestFullAccessToReminders()
        return granted == true
    }

    /// Calendars or lists you can add to, grouped by account.
    func writable(_ kind: Kind) -> [EKCalendar] {
        guard hasAccess(kind) else { return [] }
        return store.calendars(for: Self.entity(kind)).filter(\.allowsContentModifications)
            .sorted { ($0.source.title, $0.title) < ($1.source.title, $1.title) }
    }

    func all(_ kind: Kind) -> [EKCalendar] {
        guard hasAccess(kind) else { return [] }
        return store.calendars(for: Self.entity(kind)).sorted { ($0.source.title, $0.title) < ($1.source.title, $1.title) }
    }

    func calendar(id: String?) -> EKCalendar? { id.flatMap(store.calendar(withIdentifier:)) }

    nonisolated static func defaultKey(_ kind: Kind) -> String { "appleDefault.\(kind.rawValue)" }
    nonisolated static func botKey(_ kind: Kind, profile: String) -> String { "appleBot.\(kind.rawValue).\(profile)" }
    nonisolated static let visibleKey = "appleVisible.event"

    /// Order of preference: what you picked on the card, the calendar the bot named, the bot's own
    /// setting, your default, then iOS's default. A deleted calendar is skipped.
    func resolve(_ kind: Kind, profile: String?, named: String?, picked: String?) -> EKCalendar? {
        let writable = writable(kind)
        let defaults = UserDefaults.standard
        let byID = { (id: String?) in writable.first { $0.calendarIdentifier == id } }
        if let found = byID(picked) { return found }
        if let named, let found = writable.first(where: { $0.title.localizedCaseInsensitiveCompare(named) == .orderedSame }) {
            return found
        }
        if let profile, let found = byID(defaults.string(forKey: Self.botKey(kind, profile: profile))) { return found }
        if let found = byID(defaults.string(forKey: Self.defaultKey(kind))) { return found }
        return kind == .event ? store.defaultCalendarForNewEvents : store.defaultCalendarForNewReminders()
    }

    /// Calendars checked for clashes. Nil means all of them.
    var visibleCalendarIDs: Set<String>? {
        (UserDefaults.standard.stringArray(forKey: Self.visibleKey)).map(Set.init)
    }

    /// The calendar an added card's first item went to.
    func addedTo(card: String) -> EKCalendar? {
        added(card: card).first.flatMap { store.calendarItem(withIdentifier: $0)?.calendar }
    }

    // MARK: Dates

    /// Accepts ISO 8601 with an offset, with or without fractional seconds, or a plain date.
    nonisolated static func date(_ text: String?) -> (date: Date, dateOnly: Bool)? {
        guard let text, !text.isEmpty else { return nil }
        let full = ISO8601DateFormatter()
        if let date = full.date(from: text) { return (date, false) }
        full.formatOptions.insert(.withFractionalSeconds)
        if let date = full.date(from: text) { return (date, false) }
        let day = DateFormatter()
        day.calendar = Calendar(identifier: .gregorian)
        day.locale = Locale(identifier: "en_US_POSIX")
        day.dateFormat = "yyyy-MM-dd"
        return day.date(from: text).map { ($0, true) }
    }

    /// An hour by default, a full day for all-day events.
    nonisolated static func span(_ event: RichCard.Event) -> (start: Date, end: Date, allDay: Bool)? {
        guard let start = date(event.start) else { return nil }
        let allDay = event.allDay == true || start.dateOnly
        let fallback = start.date.addingTimeInterval(allDay ? 86_400 : 3_600)
        let end = date(event.end)?.date ?? fallback
        return (start.date, max(end, start.date), allDay)
    }

    // MARK: Memory of what each card added

    private func key(_ card: String) -> String { "appleItems.\(card)" }
    func added(card: String) -> [String] { UserDefaults.standard.stringArray(forKey: key(card)) ?? [] }
    private func remember(_ ids: [String], card: String) { UserDefaults.standard.set(ids, forKey: key(card)) }

    // MARK: Calendar

    var canReadCalendar: Bool { EKEventStore.authorizationStatus(for: .event) == .fullAccess }

    /// Your other events in the same time, if Calendar access was granted. It's never requested just to look.
    func conflicts(with event: RichCard.Event) -> [String] {
        guard canReadCalendar, let span = Self.span(event), !span.allDay else { return [] }
        let visible = visibleCalendarIDs
        let calendars = visible.map { ids in all(.event).filter { ids.contains($0.calendarIdentifier) } }
        if calendars?.isEmpty == true { return [] }
        let predicate = store.predicateForEvents(withStart: span.start, end: span.end, calendars: calendars)
        return store.events(matching: predicate)
            .filter { !$0.isAllDay && $0.title != event.title }
            .map { $0.title ?? "Busy" }
    }

    // MARK: Tidings

    /// The next two weeks from the calendars you chose to check, a line each, for Tidings to read.
    /// Empty without Calendar access, which is never requested just for this.
    ///
    /// `events(matching:)` is synchronous and reads every event in the fortnight, so this runs away from the
    /// main thread. It uses an event store of its own, since the shared one belongs to the main actor and
    /// EventKit's objects shouldn't cross threads. Only plain lines come back.
    nonisolated static func comingEvents(days: Int = 14, limit: Int = 80) async -> [TidingsItem] {
        await Task.detached(priority: .utility) { readComingEvents(days: days, limit: limit) }.value
    }

    private nonisolated static func readComingEvents(days: Int, limit: Int) -> [TidingsItem] {
        guard EKEventStore.authorizationStatus(for: .event) == .fullAccess else { return [] }
        let store = EKEventStore()
        let visible = UserDefaults.standard.stringArray(forKey: visibleKey).map(Set.init)
        let calendars = visible.map { ids in store.calendars(for: .event).filter { ids.contains($0.calendarIdentifier) } }
        if calendars?.isEmpty == true { return [] }
        let start = Date()
        let end = Calendar.current.date(byAdding: .day, value: days, to: start) ?? start
        let events = store.events(matching: store.predicateForEvents(withStart: start, end: end, calendars: calendars))
        return events.sorted { $0.startDate < $1.startDate }.prefix(limit).map { event in
            let day = event.startDate.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
            let time = event.isAllDay ? "all day"
                : "\(event.startDate.formatted(date: .omitted, time: .shortened)) to \(event.endDate.formatted(date: .omitted, time: .shortened))"
            let place = (event.location ?? "").split(separator: "\n").first.map { ", at \($0)" } ?? ""
            return TidingsItem(line: "\(day), \(time): \(event.title ?? "Busy")\(place) [\(event.calendar.title)]",
                               // When it starts, then the name it goes by on every device signed in to that calendar.
                               open: "\(Int(event.startDate.timeIntervalSince1970))|\(event.calendarItemExternalIdentifier ?? "")")
        }
    }

    /// The event a card is about, found by the name it has on every device and when it starts, since a
    /// repeating event shares one name across all its days.
    func event(named name: String, startingAt start: Date) -> EKEvent? {
        guard canReadCalendar, !name.isEmpty else { return nil }
        let around = store.predicateForEvents(withStart: start.addingTimeInterval(-60), end: start.addingTimeInterval(86_400), calendars: nil)
        return store.events(matching: around)
            .filter { $0.calendarItemExternalIdentifier == name }
            .min { abs($0.startDate.timeIntervalSince(start)) < abs($1.startDate.timeIntervalSince(start)) }
    }

    /// Reminders not yet done, soonest first, a line each.
    func openReminders(limit: Int = 60) async -> [TidingsItem] {
        guard hasAccess(.reminder) else { return [] }
        let predicate = store.predicateForIncompleteReminders(withDueDateStarting: nil, ending: nil, calendars: nil)
        return await withCheckedContinuation { continuation in
            // EventKit answers on a queue of its own. Without @Sendable the closure would belong to the
            // main actor, be checked for the main thread when called, and stop the app.
            store.fetchReminders(matching: predicate) { @Sendable found in
                let sorted = (found ?? []).sorted {
                    ($0.dueDateComponents?.date ?? .distantFuture) < ($1.dueDateComponents?.date ?? .distantFuture)
                }
                continuation.resume(returning: sorted.prefix(limit).map { reminder in
                    let due = reminder.dueDateComponents?.date.map { ", due \($0.formatted(.dateTime.month(.abbreviated).day()))" } ?? ""
                    return TidingsItem(line: "\(reminder.title ?? "Reminder")\(due) [\(reminder.calendar.title)]",
                                       open: reminder.calendarItemIdentifier)
                })
            }
        }
    }

    func addEvent(_ event: RichCard.Event, card: String, to calendar: EKCalendar?) async throws {
        guard added(card: card).isEmpty else { return }
        guard try await store.requestFullAccessToEvents() else { throw Failure.denied("Calendar") }
        guard let span = Self.span(event) else { throw Failure.invalid }
        // Already there, for example because the bot added it on the Mac: keep that one.
        let nearby = store.events(matching: store.predicateForEvents(withStart: span.start, end: span.end, calendars: nil))
        if let existing = nearby.first(where: { $0.title == event.title && $0.startDate == span.start }) {
            remember([existing.calendarItemIdentifier], card: card)
            return
        }
        let item = EKEvent(eventStore: store)
        item.title = event.title
        item.startDate = span.start
        item.endDate = span.end
        item.isAllDay = span.allDay
        item.location = event.location
        item.notes = event.notes
        item.calendar = calendar ?? store.defaultCalendarForNewEvents
        try store.save(item, span: .thisEvent)
        remember([item.calendarItemIdentifier], card: card)
    }

    // MARK: Reminders

    func addReminders(_ reminders: [RichCard.Reminder], card: String, to list: EKCalendar?) async throws {
        guard added(card: card).isEmpty else { return }
        guard try await store.requestFullAccessToReminders() else { throw Failure.denied("Reminders") }
        var ids: [String] = []
        for reminder in reminders {
            let item = EKReminder(eventStore: store)
            item.title = reminder.title
            item.notes = reminder.notes
            item.calendar = list ?? store.defaultCalendarForNewReminders()
            if let due = Self.date(reminder.due) {
                let parts: Set<Calendar.Component> = due.dateOnly ? [.year, .month, .day] : [.year, .month, .day, .hour, .minute]
                item.dueDateComponents = Calendar.current.dateComponents(parts, from: due.date)
                if !due.dateOnly { item.addAlarm(EKAlarm(absoluteDate: due.date)) }
            }
            try store.save(item, commit: false)
            ids.append(item.calendarItemIdentifier)
        }
        try store.commit()
        remember(ids, card: card)
    }

    func isDone(_ id: String) -> Bool {
        (store.calendarItem(withIdentifier: id) as? EKReminder)?.isCompleted ?? false
    }

    func setDone(_ done: Bool, id: String) throws {
        guard let item = store.calendarItem(withIdentifier: id) as? EKReminder else { return }
        item.isCompleted = done
        try store.save(item, commit: true)
    }
}

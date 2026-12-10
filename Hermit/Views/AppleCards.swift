import EventKit
import SwiftUI

/// Shows which calendar or list a card will use, and lets you change it before adding.
/// After adding, it shows where the items went.
struct AppleDestination: View {
    let kind: AppleItems.Kind
    let profile: String?
    let named: String?
    let cardID: String?
    @Binding var picked: String?
    var added: Bool
    var refresh: Int

    private var current: EKCalendar? {
        _ = refresh
        if added, let cardID, let calendar = AppleItems.shared.addedTo(card: cardID) { return calendar }
        return AppleItems.shared.resolve(kind, profile: profile, named: named, picked: picked)
    }

    var body: some View {
        HStack(spacing: 8) {
            Text(added ? "Added to" : "Adds to").foregroundStyle(Theme.tertiary).fixedSize()
            if let current, AppleItems.shared.hasAccess(kind) {
                if added {
                    name(current)
                } else {
                    Menu {
                        ForEach(AppleItems.shared.writable(kind), id: \.calendarIdentifier) { calendar in
                            Button(calendar.title) { picked = calendar.calendarIdentifier }
                        }
                    } label: {
                        HStack(spacing: 4) {
                            name(current)
                            Image(systemName: "chevron.up.chevron.down").font(.system(size: scaled(11), weight: .semibold))
                                .foregroundStyle(Theme.tertiary)
                        }
                    }
                }
            } else {
                Text(named ?? (kind == .event ? "Your default calendar" : "Your default list"))
                    .foregroundStyle(Theme.secondary)
            }
            Spacer(minLength: 0)
        }
        .font(.system(size: scaled(15)))
        .accessibilityElement(children: .combine)
    }

    private func name(_ calendar: EKCalendar) -> some View {
        HStack(spacing: 6) {
            Circle().fill(Color(cgColor: calendar.cgColor)).frame(width: 9, height: 9)
            Text(calendar.title).foregroundStyle(Theme.primary).lineLimit(1)
        }
    }
}

/// The native part of a Calendar card: a date tile, the time, any clashes, and Add.
struct EventCardBody: View {
    @State private var cheers = 0
    let event: RichCard.Event
    let cardID: String?
    var profile: String?
    @State private var picked: String?
    @State private var refresh = 0
    @State private var added = false
    @State private var busy = false
    @State private var errorText: String?
    @State private var conflicts: [String] = []

    private var span: (start: Date, end: Date, allDay: Bool)? { AppleItems.span(event) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 14) {
                if let span {
                    VStack(spacing: 0) {
                        Text(span.start.formatted(.dateTime.month(.abbreviated)).uppercased())
                            .font(.system(size: scaled(12), weight: .semibold))
                            .foregroundStyle(Theme.danger)
                        Text(span.start.formatted(.dateTime.day()))
                            .font(.system(size: scaled(26), weight: .regular))
                            .monospacedDigit()
                    }
                    .frame(width: 54, height: 56)
                    .background(Theme.fill, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                VStack(alignment: .leading, spacing: 3) {
                    if let span {
                        Text(span.start.formatted(.dateTime.weekday(.wide)))
                            .font(.system(size: scaled(16), weight: .medium))
                        // Says the end's day when it isn't the start's, which "11 PM – 1 AM" didn't.
                        // An all-day event with no end of its own is one day.
                        let last = !span.allDay ? span.end
                            : AppleItems.date(event.end) == nil ? span.start : InviteCardBody.lastDay(start: span.start, end: span.end)
                        Text(InviteCardBody.times(start: span.start, end: last, allDay: span.allDay))
                            .font(.system(size: scaled(15)))
                            .foregroundStyle(Theme.secondary)
                    }
                    if let location = event.location {
                        Label(location, systemImage: "mappin.and.ellipse")
                            .font(.system(size: scaled(15)))
                            .foregroundStyle(Theme.secondary)
                            .lineLimit(2)
                    }
                }
            }
            AppleDestination(kind: .event, profile: profile, named: event.calendar, cardID: cardID,
                             picked: $picked, added: added, refresh: refresh)
            if !conflicts.isEmpty {
                Label("Overlaps \(conflicts.prefix(2).joined(separator: ", "))", systemImage: "exclamationmark.triangle")
                    .font(.system(size: scaled(14)))
                    .foregroundStyle(Theme.danger)
                    .lineLimit(2)
            }
            if let errorText {
                Text(errorText).font(.system(size: scaled(14))).foregroundStyle(Theme.danger)
            }
            HStack {
                Spacer()
                if added {
                    // Whole seconds, the form the Tidings buttons already use with Calendar.
                    Button { UIApplication.shared.open(URL(string: "calshow:\(Int(span?.start.timeIntervalSinceReferenceDate ?? 0))")!) } label: {
                        Label("Added", systemImage: "checkmark").font(.system(size: scaled(16), weight: .medium))
                    }
                    .accessibilityHint("Opens Calendar")
                    .buttonStyle(.plain)
                    .foregroundStyle(Theme.secondary)
                    .celebrate(cheers)
                } else {
                    Button { add() } label: {
                        Text(busy ? "Adding…" : "Add to Calendar")
                            .font(.system(size: scaled(16), weight: .semibold))
                            .foregroundStyle(Theme.pillText)
                            .padding(.horizontal, 18)
                            .frame(height: scaledHeight(38))
                            .background(Theme.pill, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .disabled(busy || cardID == nil)
                }
            }
        }
        .task {
            if let cardID { added = !AppleItems.shared.added(card: cardID).isEmpty }
            conflicts = AppleItems.shared.conflicts(with: event)
        }
    }

    private func add() {
        guard let cardID else { return }
        busy = true
        errorText = nil
        Task {
            do {
                guard await AppleItems.shared.requestAccess(.event) else { throw AppleItems.Failure.denied("Calendar") }
                let calendar = AppleItems.shared.resolve(.event, profile: profile, named: event.calendar, picked: picked)
                try await AppleItems.shared.addEvent(event, card: cardID, to: calendar)
                added = true
                refresh += 1
                conflicts = AppleItems.shared.conflicts(with: event)
                Haptics.success()
                cheers += 1
            } catch {
                errorText = error.localizedDescription
            }
            busy = false
        }
    }
}

/// The native part of a Reminders card: a checklist that becomes real reminders, then ticks them off.
struct RemindersCardBody: View {
    @State private var cheers = 0
    let reminders: [RichCard.Reminder]
    let cardID: String?
    var list: String?
    var profile: String?
    @State private var picked: String?
    @State private var refresh = 0
    @State private var ids: [String] = []
    @State private var done: Set<String> = []
    @State private var busy = false
    @State private var errorText: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(reminders.enumerated()), id: \.offset) { index, reminder in
                let id = index < ids.count ? ids[index] : nil
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Button { if let id { toggle(id) } } label: {
                        Image(systemName: id.map(done.contains) == true ? "checkmark.circle.fill" : "circle")
                            .font(.system(size: scaled(20)))
                            .foregroundStyle(id == nil ? Theme.tertiary : Theme.primary)
                    }
                    .buttonStyle(.plain)
                    .disabled(id == nil)
                    // Named for the reminder, since "Done" alone doesn't say which.
                    .accessibilityLabel(reminder.title)
                    .accessibilityValue(id.map(done.contains) == true ? "Done" : "Not done")
                    VStack(alignment: .leading, spacing: 2) {
                        Text(reminder.title)
                            .font(.system(size: scaled(16)))
                            .strikethrough(id.map(done.contains) == true)
                        if let due = AppleItems.date(reminder.due) {
                            Text(due.dateOnly ? due.date.formatted(date: .abbreviated, time: .omitted)
                                              : due.date.formatted(date: .abbreviated, time: .shortened))
                                .font(.system(size: scaled(14)))
                                .foregroundStyle(Theme.secondary)
                        }
                    }
                }
                .padding(.vertical, 8)
                if index < reminders.count - 1 { Rectangle().fill(Theme.hairline).frame(height: 1).padding(.leading, 32) }
            }
            AppleDestination(kind: .reminder, profile: profile, named: list, cardID: cardID,
                             picked: $picked, added: !ids.isEmpty, refresh: refresh)
                .padding(.top, 8)
            if let errorText {
                Text(errorText).font(.system(size: scaled(14))).foregroundStyle(Theme.danger).padding(.top, 8)
            }
            HStack {
                Spacer()
                if ids.isEmpty {
                    Button { add() } label: {
                        Text(busy ? "Adding…" : reminders.count == 1 ? "Add to Reminders" : "Add \(reminders.count) to Reminders")
                            .font(.system(size: scaled(16), weight: .semibold))
                            .foregroundStyle(Theme.pillText)
                            .padding(.horizontal, 18)
                            .frame(height: scaledHeight(38))
                            .background(Theme.pill, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .disabled(busy || cardID == nil)
                } else {
                    Button { UIApplication.shared.open(URL(string: "x-apple-reminderkit://")!) } label: {
                        Label("In Reminders", systemImage: "checkmark").font(.system(size: scaled(16), weight: .medium))
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(Theme.secondary)
                    .celebrate(cheers)
                }
            }
            .padding(.top, 10)
        }
        .task { refreshItems() }
    }

    private func refreshItems() {
        guard let cardID else { return }
        ids = AppleItems.shared.added(card: cardID)
        done = Set(ids.filter(AppleItems.shared.isDone))
    }

    private func add() {
        guard let cardID else { return }
        busy = true
        errorText = nil
        Task {
            do {
                guard await AppleItems.shared.requestAccess(.reminder) else { throw AppleItems.Failure.denied("Reminders") }
                let target = AppleItems.shared.resolve(.reminder, profile: profile, named: list, picked: picked)
                try await AppleItems.shared.addReminders(reminders, card: cardID, to: target)
                refreshItems()
                refresh += 1
                Haptics.success()
            } catch {
                errorText = error.localizedDescription
            }
            busy = false
        }
    }

    private func toggle(_ id: String) {
        let finished = !done.contains(id)
        do {
            try AppleItems.shared.setDone(finished, id: id)
            if finished { done.insert(id) } else { done.remove(id) }
            Haptics.step()
            // Every item ticked off
            if finished, done.count == ids.count {
                Haptics.success()
                cheers += 1
            }
        } catch {
            errorText = error.localizedDescription
        }
    }
}

import EventKit
import SwiftUI

/// Where new events or reminders go by default, and which calendars count for clashes.
struct AppleSettingsView: View {
    let kind: AppleItems.Kind
    @Environment(\.dismiss) private var dismiss
    @State private var hasAccess = false
    @State private var refresh = 0

    private var defaults: UserDefaults { .standard }
    private var title: String { kind == .event ? "Calendar" : "Reminders" }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 14) {
                    GlassCircleButton(systemName: "chevron.left", label: "Back") { dismiss() }
                    Text(title).font(.system(size: scaled(19)))
                }
                if hasAccess {
                    let _ = refresh
                    Text(kind == .event ? "Add new events to" : "Add new reminders to").sectionLabel()
                    CalendarChoiceList(kind: kind, key: AppleItems.defaultKey(kind), allowsDefault: false) { refresh += 1 }
                    Text("Each bot can use its own, in its profile. A card shows where it will add, and you can change it there.")
                        .font(.system(size: scaled(13))).foregroundStyle(Theme.secondary)
                    if kind == .event {
                        Text("Check for clashes in").sectionLabel()
                        SettingsCard {
                            let calendars = AppleItems.shared.all(.event)
                            ForEach(calendars, id: \.calendarIdentifier) { calendar in
                                ToggleRow(title: calendar.title, subtitle: calendar.source.title,
                                          isOn: Binding(get: { isVisible(calendar) }, set: { setVisible($0, calendar, all: calendars) }))
                                if calendar != calendars.last { CardDivider() }
                            }
                        }
                    }
                } else {
                    Text("Hermit needs access to \(title) to list your \(kind == .event ? "calendars" : "lists").")
                        .foregroundStyle(Theme.secondary)
                    Button("Allow access") { Task { hasAccess = await AppleItems.shared.requestAccess(kind) } }
                        .buttonStyle(.prominent)
                }
            }
            .padding(16)
        }
        .foregroundStyle(Theme.primary)
        .background(Theme.surface)
        .toolbar(.hidden, for: .navigationBar)
        .task { hasAccess = AppleItems.shared.hasAccess(kind) }
    }

    private func isVisible(_ calendar: EKCalendar) -> Bool {
        _ = refresh
        return AppleItems.shared.visibleCalendarIDs?.contains(calendar.calendarIdentifier) ?? true
    }

    private func setVisible(_ on: Bool, _ calendar: EKCalendar, all: [EKCalendar]) {
        var ids = AppleItems.shared.visibleCalendarIDs ?? Set(all.map(\.calendarIdentifier))
        if on { ids.insert(calendar.calendarIdentifier) } else { ids.remove(calendar.calendarIdentifier) }
        defaults.set(Array(ids), forKey: AppleItems.visibleKey)
        refresh += 1
    }
}

/// A bot's own calendar or list, or the default.
struct BotCalendarView: View {
    let kind: AppleItems.Kind
    let bot: Bot
    @Environment(\.dismiss) private var dismiss
    @State private var hasAccess = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 14) {
                    GlassCircleButton(systemName: "chevron.left", label: "Back") { dismiss() }
                    Text(kind == .event ? "Calendar" : "Reminders List").font(.system(size: scaled(19)))
                }
                if hasAccess {
                    CalendarChoiceList(kind: kind, key: AppleItems.botKey(kind, profile: bot.profile), allowsDefault: true) {}
                    Text("Where \(bot.name)'s cards add \(kind == .event ? "events" : "reminders"), unless you pick another on the card.")
                        .font(.system(size: scaled(13))).foregroundStyle(Theme.secondary)
                } else {
                    Button("Allow access") { Task { hasAccess = await AppleItems.shared.requestAccess(kind) } }
                        .buttonStyle(.prominent)
                }
            }
            .padding(16)
        }
        .foregroundStyle(Theme.primary)
        .background(Theme.surface)
        .toolbar(.hidden, for: .navigationBar)
        .task { hasAccess = AppleItems.shared.hasAccess(kind) }
    }

    static func label(kind: AppleItems.Kind, profile: String) -> String {
        let id = UserDefaults.standard.string(forKey: AppleItems.botKey(kind, profile: profile))
        return AppleItems.shared.calendar(id: id)?.title ?? "Default"
    }
}

/// One choice among writable calendars or lists, saved under `key`.
struct CalendarChoiceList: View {
    let kind: AppleItems.Kind
    let key: String
    let allowsDefault: Bool
    let changed: () -> Void
    @State private var selected: String?

    var body: some View {
        SettingsCard {
            if allowsDefault {
                row("Use default", subtitle: nil, color: nil, id: nil)
                CardDivider()
            }
            let calendars = AppleItems.shared.writable(kind)
            ForEach(calendars, id: \.calendarIdentifier) { calendar in
                row(calendar.title, subtitle: calendar.source.title, color: Color(cgColor: calendar.cgColor), id: calendar.calendarIdentifier)
                if calendar != calendars.last { CardDivider() }
            }
        }
        .onAppear {
            selected = UserDefaults.standard.string(forKey: key)
                ?? (allowsDefault ? nil : AppleItems.shared.resolve(kind, profile: nil, named: nil, picked: nil)?.calendarIdentifier)
        }
    }

    private func row(_ title: String, subtitle: String?, color: Color?, id: String?) -> some View {
        Button {
            Haptics.step()
            selected = id
            UserDefaults.standard.set(id, forKey: key)
            changed()
        } label: {
            HStack(spacing: 10) {
                if let color { Circle().fill(color).frame(width: 10, height: 10) }
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.system(size: scaled(17)))
                    if let subtitle { Text(subtitle).font(.system(size: scaled(13))).foregroundStyle(Theme.secondary) }
                }
                Spacer()
                if selected == id { Image(systemName: "checkmark").font(.system(size: scaled(15), weight: .semibold)) }
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 11)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

private extension Text {
    func sectionLabel() -> some View {
        font(.system(size: scaled(14), weight: .medium)).foregroundStyle(Theme.secondary).padding(.horizontal, 4)
    }
}

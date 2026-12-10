import SwiftUI

/// The native part of a Calendar card for a meeting with guests. Everything on it can be changed before
/// it goes: the Mac then makes the event in Google Calendar, and Google emails the invitations.
struct InviteCardBody: View {
    let event: RichCard.Event
    let cardID: String
    let chat: ChatModel

    struct Guest: Identifiable, Equatable {
        let id = UUID()
        /// What the bot called them, when it didn't know their address.
        var name: String
        var email: String
        /// Arrived without an address, so it keeps its field until the card goes. Switching to plain text as
        /// soon as the typing looked like an address ("sam@gmail.c") took the field away mid-word.
        var asked = false

        var isReady: Bool { InviteCardBody.isEmail(email) }
    }

    /// What went out, kept on this device so the card shows it again after a reload. The bot's card still
    /// holds what it first suggested, before any changes made here.
    private struct Sent: Codable {
        var title: String
        var start: Date
        var end: Date
        var allDay: Bool
        var location: String
        var guests: [String]
    }

    @State private var title = ""
    @State private var start = Date.now
    @State private var end = Date.now
    @State private var allDay = false
    @State private var location = ""
    @State private var guests: [Guest] = []
    @State private var adding = ""
    @State private var meet = false
    @State private var accounts: [String] = []
    @State private var chosen: String?
    @State private var editing = false
    @State private var sending = false
    @State private var errorText: String?
    /// The Mac couldn't be asked for its accounts, which isn't the same as it having none.
    @State private var unreachable = false
    @State private var receipt: InviteReceipt?
    @State private var conflicts: [String] = []
    @State private var cheers = 0
    /// Filled from the card once. Its `.task` runs again whenever the card scrolls back into view, and
    /// filling again then threw away whatever had been changed.
    @State private var filled = false
    @Environment(\.openURL) private var openURL
    @AppStorage("invite.account") private var lastAccount = ""

    private var account: String? {
        [chosen, lastAccount].compactMap { $0 }.first { accounts.contains($0) } ?? accounts.first
    }

    private var sent: Bool { receipt != nil }
    private var ready: Bool { blocker == nil && account != nil }

    /// What stands between the card and Send invites, said beside the button. Without it a greyed-out
    /// button gave no reason once the last guest was removed or the title was cleared.
    private var blocker: String? {
        if title.trimmingCharacters(in: .whitespaces).isEmpty { return "Add a title" }
        if guests.isEmpty { return "Add a guest" }
        if let waiting = guests.first(where: { !$0.isReady }) {
            return "Add \(waiting.name.isEmpty ? "an" : "\(waiting.name)\u{2019}s") address"
        }
        // A meeting that ends as it starts is a slip, though an all-day one can be a single day.
        if allDay ? end < start : end <= start { return "Check the end time" }
        return nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            when
            if editing && !sent { editor }
            if !location.isEmpty, !editing {
                Label(location, systemImage: "mappin.and.ellipse").font(.system(size: scaled(15))).foregroundStyle(Theme.secondary).lineLimit(2)
            }
            guestList
            if !sent {
                Toggle(isOn: $meet) {
                    Label("Google Meet link", systemImage: "video").font(.system(size: scaled(15)))
                }
                .tint(.green)
                from
            }
            if !conflicts.isEmpty, !sent {
                Label("Overlaps \(conflicts.prefix(2).joined(separator: ", "))", systemImage: "exclamationmark.triangle")
                    .font(.system(size: scaled(14))).foregroundStyle(Theme.danger).lineLimit(2)
            }
            if let errorText {
                Text(errorText).font(.system(size: scaled(14))).foregroundStyle(Theme.danger)
            }
            footer
        }
        .task {
            if !filled {
                filled = true
                fill()
                receipt = chat.invite(onCard: cardID)
                if receipt != nil { restore() }
                conflicts = AppleItems.shared.conflicts(with: event)
            }
            // Asked again on coming back into view while there are none, in case the Mac was out of reach.
            if receipt == nil, accounts.isEmpty {
                do {
                    accounts = try await chat.calendarAccounts()
                    unreachable = false
                } catch {
                    unreachable = true
                }
            }
        }
    }

    private var sentKey: String { "inviteSent.\(chat.bot.sessionId ?? chat.bot.profile):\(cardID)" }

    private func remember() {
        let sent = Sent(title: title, start: start, end: end, allDay: allDay, location: location, guests: guests.map(\.email))
        UserDefaults.standard.set(try? JSONEncoder().encode(sent), forKey: sentKey)
    }

    /// Shows what went out. A card sent before this was kept shows the bot's version, with each guest as
    /// whatever the bot had for them.
    private func restore() {
        guard let data = UserDefaults.standard.data(forKey: sentKey), let sent = try? JSONDecoder().decode(Sent.self, from: data) else { return }
        (title, start, end, allDay, location) = (sent.title, sent.start, sent.end, sent.allDay, sent.location)
        guests = sent.guests.map { Guest(name: "", email: $0) }
    }

    private var when: some View {
        HStack(alignment: .top, spacing: 14) {
            VStack(spacing: 0) {
                Text(start.formatted(.dateTime.month(.abbreviated)).uppercased())
                    .font(.system(size: scaled(12), weight: .semibold)).foregroundStyle(Theme.danger)
                Text(start.formatted(.dateTime.day())).font(.system(size: scaled(26))).monospacedDigit()
            }
            .frame(width: 54, height: 56)
            .background(Theme.fill, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            VStack(alignment: .leading, spacing: 3) {
                Text(start.formatted(.dateTime.weekday(.wide))).font(.system(size: scaled(16), weight: .medium))
                Text(Self.times(start: start, end: end, allDay: allDay))
                    .font(.system(size: scaled(15))).foregroundStyle(Theme.secondary)
            }
            Spacer(minLength: 0)
            if !sent {
                Button(editing ? "Done" : "Edit") { withAnimation(.snappy) { editing.toggle() } }
                    .font(.system(size: scaled(15), weight: .semibold))
                    .buttonStyle(.plain)
                    .foregroundStyle(Theme.secondary)
                    .accessibilityLabel(editing ? "Done editing" : "Edit meeting")
            }
        }
    }

    private var editor: some View {
        VStack(spacing: 8) {
            field("Title", text: $title)
            Toggle("All day", isOn: $allDay).font(.system(size: scaled(15))).tint(.green)
                .onChange(of: allDay) { _, now in
                    // An all-day event's last day can be its first, which as times would be a meeting
                    // that ends at the moment it starts: give it an hour instead.
                    if !now, end <= start { end = start.addingTimeInterval(3_600) }
                }
            DatePicker("Starts", selection: $start, displayedComponents: allDay ? [.date] : [.date, .hourAndMinute])
                .font(.system(size: scaled(15)))
                .onChange(of: start) { before, now in end = end.addingTimeInterval(now.timeIntervalSince(before)) }
            DatePicker("Ends", selection: $end, in: start..., displayedComponents: allDay ? [.date] : [.date, .hourAndMinute])
                .font(.system(size: scaled(15)))
            field("Location", text: $location)
        }
        .transition(.opacity)
    }

    private func field(_ name: String, text: Binding<String>) -> some View {
        TextField(name, text: text)
            .font(.system(size: scaled(15)))
            .padding(.horizontal, 12)
            .frame(height: scaledHeight(38))
            .background(Theme.fill, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private var guestList: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(sent ? "Invited" : "Guests").font(.system(size: scaled(13))).foregroundStyle(Theme.tertiary)
            ForEach($guests) { $guest in
                HStack(spacing: 8) {
                    Image(systemName: guest.isReady ? "person.crop.circle" : "person.crop.circle.badge.questionmark")
                        .foregroundStyle(guest.isReady ? Theme.secondary : Theme.danger)
                    if sent || guest.isReady && !editing && !guest.asked {
                        Text(guest.email.isEmpty ? guest.name : guest.email).font(.system(size: scaled(15))).lineLimit(1)
                    } else {
                        // The bot knew who, and not where to reach them. The invitation waits for an address.
                        TextField(guest.name.isEmpty ? "Email address" : "\(guest.name)\u{2019}s email", text: $guest.email)
                            .font(.system(size: scaled(15)))
                            .keyboardType(.emailAddress)
                            .textContentType(.emailAddress)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                    }
                    Spacer(minLength: 0)
                    if !sent {
                        Button { withAnimation(.snappy) { guests.removeAll { $0.id == guest.id } } } label: {
                            // Taller than drawn, short of overlapping the next guest's.
                            Image(systemName: "xmark").font(.system(size: scaled(11), weight: .bold)).foregroundStyle(Theme.tertiary)
                                .frame(width: 44, height: 34)
                                .contentShape(Rectangle())
                                .padding(.horizontal, -9)
                                .padding(.vertical, -4)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Remove \(guest.email.isEmpty ? guest.name : guest.email)")
                    }
                }
            }
            if !sent {
                HStack(spacing: 8) {
                    Image(systemName: "plus.circle").foregroundStyle(Theme.tertiary)
                    TextField("Add a guest\u{2019}s email", text: $adding)
                        .font(.system(size: scaled(15)))
                        .keyboardType(.emailAddress)
                        .textContentType(.emailAddress)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .submitLabel(.done)
                        .onSubmit(addGuest)
                    if Self.isEmail(adding) {
                        Button("Add", action: addGuest).font(.system(size: scaled(15), weight: .semibold)).buttonStyle(.plain)
                    }
                }
            }
        }
    }

    @ViewBuilder private var from: some View {
        HStack(spacing: 8) {
            Text("From").foregroundStyle(Theme.tertiary)
            if accounts.count > 1 {
                Menu {
                    ForEach(accounts, id: \.self) { name in Button(name) { chosen = name } }
                } label: {
                    HStack(spacing: 4) {
                        Text(account ?? "").foregroundStyle(Theme.primary).lineLimit(1)
                        Image(systemName: "chevron.up.chevron.down").font(.system(size: scaled(11), weight: .semibold)).foregroundStyle(Theme.tertiary)
                    }
                }
            } else {
                Text(account ?? (unreachable ? "Can\u{2019}t reach your \(Host.name)" : "No Google account on the \(Host.name)")).foregroundStyle(Theme.secondary).lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .font(.system(size: scaled(15)))
    }

    private var footer: some View {
        HStack(spacing: 12) {
            if let receipt {
                let count = receipt.guests ?? guests.count
                Label("Invited \(count == 1 ? "1 person" : "\(count) people")", systemImage: "checkmark")
                    .font(.system(size: scaled(16), weight: .medium)).foregroundStyle(Theme.secondary)
                    .celebrate(cheers)
                Spacer()
                if let link = (receipt.meet ?? receipt.link).flatMap(URL.init(string:)) {
                    Button(receipt.meet == nil ? "Open event" : "Open Meet") { openURL(link) }
                        .font(.system(size: scaled(15), weight: .semibold)).buttonStyle(.plain)
                }
            } else {
                if let blocker {
                    Text(blocker).font(.system(size: scaled(13))).foregroundStyle(Theme.tertiary).lineLimit(1)
                }
                Spacer()
                Button(action: send) {
                    Text(sending ? "Sending…" : "Send invites")
                        .font(.system(size: scaled(16), weight: .semibold))
                        .foregroundStyle(Theme.pillText)
                        .padding(.horizontal, 18)
                        .frame(height: scaledHeight(38))
                        .background(Theme.pill, in: Capsule())
                }
                .buttonStyle(.plain)
                .disabled(sending || !ready)
                .opacity(ready ? 1 : 0.4)
            }
        }
    }

    private func fill() {
        title = event.title
        location = event.location ?? ""
        meet = event.meet == true
        if let span = AppleItems.span(event) {
            (start, end, allDay) = (span.start, span.end, span.allDay)
            // With no end of its own it's one day. `span` makes that end 24 hours on, which isn't midnight on
            // the day the clocks change.
            if allDay { end = AppleItems.date(event.end) == nil ? start : Self.lastDay(start: start, end: end) }
        }
        guests = Self.unique((event.guests ?? []).map(Self.guest))
    }

    private func addGuest() {
        let address = adding.trimmingCharacters(in: .whitespaces)
        guard Self.isEmail(address) else { return }
        if !guests.contains(where: { $0.email.trimmingCharacters(in: .whitespaces).lowercased() == address.lowercased() }) {
            withAnimation(.snappy) { guests.append(Guest(name: "", email: address)) }
        }
        adding = ""
    }

    private func send() {
        guard ready, let account, !sending else { return }
        if AppStore.shared.isDemo {
            // Nothing is sent in a demo. The card just celebrates as it would.
            cheers += 1
            return
        }
        sending = true
        errorText = nil
        let addresses = Self.addresses(guests)
        var fields: [String: Any] = ["account": account, "title": title.trimmingCharacters(in: .whitespaces),
                                     "guests": addresses,
                                     "meet": meet, "all_day": allDay, "location": location, "notes": event.notes ?? ""]
        if allDay {
            let day = Date.ISO8601FormatStyle(timeZone: .current).year().month().day()
            fields["start"] = start.formatted(day)
            fields["end"] = end.formatted(day)
        } else {
            let moment = Date.ISO8601FormatStyle(timeZone: .current)
            fields["start"] = start.formatted(moment)
            fields["end"] = end.formatted(moment)
        }
        let time = allDay ? start.formatted(date: .complete, time: .omitted)
                + (Calendar.current.isDate(start, inSameDayAs: end) ? "" : " to \(end.formatted(date: .complete, time: .omitted))")
            : "\(start.formatted(date: .complete, time: .shortened)) to \(Self.endTime(start: start, end: end))"
        let summary = ["Title: \(fields["title"] ?? "")", "When: \(time)", "Guests: \(addresses.joined(separator: ", "))",
                       location.isEmpty ? nil : "Where: \(location)", "From: \(account)"].compactMap { $0 }.joined(separator: "\n")
        Task {
            do {
                receipt = try await chat.sendInvite(fields, summary: summary, onCard: cardID)
                guests = addresses.map { Guest(name: "", email: $0) }
                remember()
                lastAccount = account
                editing = false
                cheers += 1
            } catch {
                errorText = AppStore.friendly(error)
                Haptics.warning()
            }
            sending = false
        }
    }

    /// "sam@example.com", "Sam <sam@example.com>", or a name alone when the address isn't known.
    static func guest(_ text: String) -> Guest {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let match = text.firstMatch(of: /^(.*?)\s*<([^<>\s]+)>$/), isEmail(String(match.2)) {
            // As mail writes it, a name may be quoted: "Sam Lee" <sam@example.com>.
            let name = String(match.1).trimmingCharacters(in: CharacterSet(charactersIn: "\"' "))
            return Guest(name: name, email: String(match.2))
        }
        return isEmail(text) ? Guest(name: "", email: text) : Guest(name: text, email: "", asked: true)
    }

    static func isEmail(_ text: String) -> Bool {
        text.trimmingCharacters(in: .whitespacesAndNewlines).wholeMatch(of: /[^@\s<>,]+@[^@\s<>,]+\.[^@\s<>,]+/) != nil
    }

    /// Each guest once, by the address with spaces trimmed and in any case. Google would send one
    /// invitation each anyway, but the card would count a guest twice.
    static func unique(_ guests: [Guest]) -> [Guest] {
        var seen = Set<String>()
        return guests.filter { guest in
            let address = guest.email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            return seen.insert(address.isEmpty ? "name:" + guest.name.lowercased() : address).inserted
        }
    }

    /// The addresses to invite, each once, trimmed.
    static func addresses(_ guests: [Guest]) -> [String] {
        unique(guests).map { $0.email.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
    }

    /// The day an all-day event ends on. The card keeps its end as the next midnight, the way calendars
    /// do, and that's a day later than its last day. By the calendar rather than 24 hours, since the day
    /// the clocks go forward is 23 hours long and taking 24 landed on the day before the event began.
    static func lastDay(start: Date, end: Date, calendar: Calendar = .current) -> Date {
        guard end > start else { return start }
        let day = calendar.startOfDay(for: end)
        let last = day == end ? calendar.date(byAdding: .day, value: -1, to: day) ?? day : day
        return max(last, calendar.startOfDay(for: start))
    }

    /// "9:00 AM – 10:00 AM", or with the end's day when it ends on another: "11:00 PM – Sat 1:00 AM".
    /// All day, with the last day when there's more than one.
    static func times(start: Date, end: Date, allDay: Bool, calendar: Calendar = .current) -> String {
        if allDay {
            return calendar.isDate(start, inSameDayAs: end) || end < start
                ? "All day" : "All day, to \(end.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()))"
        }
        return "\(start.formatted(date: .omitted, time: .shortened)) – \(endTime(start: start, end: end, calendar: calendar))"
    }

    /// The end's time, with its day when that isn't the start's. Ending at midnight counts as the same day.
    static func endTime(start: Date, end: Date, calendar: Calendar = .current) -> String {
        let sameDay = end <= start || calendar.isDate(start, inSameDayAs: end.addingTimeInterval(-1))
        return sameDay ? end.formatted(date: .omitted, time: .shortened)
            : end.formatted(.dateTime.weekday(.abbreviated).hour().minute())
    }
}

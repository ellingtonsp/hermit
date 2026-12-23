import SwiftUI

/// Puts a card off until a day, or brings one back now. Not shown when the Mac doesn't know about days yet.
struct MoveCardButton: View {
    /// The day the card already waits for, when it's under Upcoming.
    var upcoming: String? = nil
    /// The new day, or nil for now.
    let move: (String?) -> Void
    @Environment(AppStore.self) private var store
    @State private var picking = false

    var body: some View {
        if store.canMoveCards {
            Menu {
                if upcoming != nil {
                    Button("Show Now", systemImage: "arrow.uturn.backward") { choose(nil) }
                }
                ForEach(CardDay.suggestions().filter { $0.day != upcoming }, id: \.day) { suggestion in
                    Button(suggestion.label, systemImage: "calendar") { choose(suggestion.day) }
                }
                Button("Pick a Day…", systemImage: "calendar.badge.clock") { picking = true }
            } label: {
                Image(systemName: "clock")
                    .font(.system(size: scaled(16), weight: .semibold))
                    .foregroundStyle(Theme.secondary)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(upcoming == nil ? "Move to another day" : "Change the day")
            .help(upcoming == nil ? "Move to another day" : "Change the day")
            .sheet(isPresented: $picking) { CardDayPicker(day: upcoming) { choose($0) } }
        }
    }

    private func choose(_ day: String?) {
        Haptics.tap()
        withAnimation(.snappy) { move(day) }
    }
}

private struct CardDayPicker: View {
    let choose: (String) -> Void
    @State private var date: Date
    @Environment(\.dismiss) private var dismiss
    private let range: ClosedRange<Date>

    init(day: String?, choose: @escaping (String) -> Void) {
        self.choose = choose
        let calendar = Calendar.current, today = calendar.startOfDay(for: .now)
        let first = calendar.date(byAdding: .day, value: 1, to: today) ?? today
        range = first...(calendar.date(byAdding: .day, value: 365, to: today) ?? first)
        _date = State(initialValue: max(first, day.flatMap { CardDay.date($0) } ?? first))
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                DatePicker("Day", selection: $date, in: range, displayedComponents: .date)
                    .datePickerStyle(.graphical)
                    .labelsHidden()
                    .padding(.horizontal, 16)
                Text("It waits under Upcoming and comes back that morning.")
                    .font(.system(size: scaled(14))).foregroundStyle(Theme.secondary)
                    .padding(.horizontal, 20)
            }
            .navigationTitle("Move to")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Move") {
                        choose(CardDay.string(date))
                        dismiss()
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationBackground(Theme.surface)
    }
}

/// The day a card in a chat is for, while it still asks. It reads the inbox itself, so a poll redraws this line
/// and not the card.
struct CardDayLine: View {
    let session: String?
    let card: String
    @Environment(AppStore.self) private var store

    var body: some View {
        if let session, let state = store.inbox[session] {
            if let day = state.upcoming?.first(where: { $0.card == card })?.due {
                label("Upcoming, \(CardDay.name(day))", symbol: "clock", late: false)
            } else if let day = state.needs.first(where: { $0.card == card })?.due {
                label(CardDay.due(day), symbol: "calendar", late: CardDay.isPast(day))
            }
        }
    }

    private func label(_ text: String, symbol: String, late: Bool) -> some View {
        CardDayLabel(text: text, symbol: symbol, late: late)
    }
}

struct CardDayLabel: View {
    let text: String
    var symbol = "calendar"
    var late = false

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: symbol).font(.system(size: scaled(11), weight: .semibold))
            Text(text).font(.system(size: scaled(13), weight: .medium))
        }
        .foregroundStyle(late ? Theme.danger : Theme.secondary)
        .accessibilityElement(children: .combine)
    }
}

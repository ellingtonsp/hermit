import SwiftUI

extension EnvironmentValues {
    /// Set by the chat, so a card that was replaced can lead to the one that took its place.
    @Entry var showCard: ReplyAction? = nil
}

/// What changed on a card since it was first sent: the latest reason, with earlier ones a tap away.
struct CardChangesView: View {
    let changes: [CardHistory.Change]
    @State private var showsAll = false

    var body: some View {
        if let latest = changes.first {
            VStack(alignment: .leading, spacing: 6) {
                Text(CardHistory.line(latest))
                if showsAll {
                    ForEach(Array(changes.dropFirst().enumerated()), id: \.offset) { Text(CardHistory.line($0.element)) }
                } else if changes.count > 1 {
                    Button("\(changes.count - 1) earlier \(changes.count == 2 ? "change" : "changes")") {
                        withAnimation(.snappy) { showsAll = true }
                    }
                    .buttonStyle(.plain)
                    .fontWeight(.semibold)
                    .frame(minHeight: 32)
                    .contentShape(Rectangle())
                }
            }
            .font(.system(size: scaled(14)))
            .foregroundStyle(Theme.secondary)
            .fixedSize(horizontal: false, vertical: true)
        }
    }
}

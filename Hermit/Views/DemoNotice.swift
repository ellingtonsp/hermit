import SwiftUI

/// Shown wherever the demo has no Mac to ask, so nothing sits on a spinner or fails with an error.
struct DemoNotice: View {
    static let text = "This is a demo with made-up bots. Connect your own Hermes to use this."
    @Environment(AppStore.self) private var store

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: "sparkles").font(.system(size: scaled(28))).foregroundStyle(Theme.tertiary)
            Text(Self.text).font(.system(size: scaled(16))).foregroundStyle(Theme.secondary).multilineTextAlignment(.center)
            Button("Connect Hermes") { store.disconnect() }.font(.system(size: scaled(16), weight: .semibold))
        }
        .padding(28)
        .frame(maxWidth: .infinity)
    }
}

/// On the inbox for the whole demo, so it's always clear these aren't real bots and how to leave.
struct DemoBanner: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "sparkles").font(.system(size: scaled(13), weight: .semibold)).foregroundStyle(Theme.secondary)
            Text("Demo with made-up bots").font(.system(size: scaled(14))).foregroundStyle(Theme.secondary)
            Spacer(minLength: 8)
            Button { store.disconnect() } label: {
                Text("Connect").font(.system(size: scaled(14), weight: .semibold)).foregroundStyle(Theme.pillText)
                    .padding(.horizontal, 14)
                    .frame(height: scaledHeight(30))
                    .background(Theme.pill, in: Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Connect Hermes")
        }
        // Solid, and one line: as glass it let the list show through and covered three rows of it.
        .padding(.leading, 14)
        .padding(.trailing, 8)
        .padding(.vertical, 7)
        .background(Theme.surface, in: Capsule())
        .padding(.horizontal, 14)
    }
}

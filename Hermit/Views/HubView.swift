import SwiftUI

/// Behind the grid button on the inbox: the things your bots have and do, away from app settings.
struct HubView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    HStack(spacing: 14) {
                        GlassCircleButton(systemName: "xmark", label: "Close") { dismiss() }
                        Text("Your Bots").font(.system(size: scaled(19)))
                    }
                    SettingsCard {
                        row("Routines", "Things your bots do on a schedule", icon: "clock.arrow.2.circlepath") { RoutinesView() }
                        CardDivider()
                        row("Tools and Skills", "What your bots can use and have learned", icon: "wrench.and.screwdriver") { ConnectAppsView() }
                        CardDivider()
                        row("Connectors", "Sign in to Notion, Linear and your own", icon: "point.3.connected.trianglepath.dotted") { ConnectorsView() }
                        CardDivider()
                        row("Usage", "Tokens and cost for each bot", icon: "chart.bar") { UsageView() }
                    }
                }
                .padding(16)
            }
            .foregroundStyle(Theme.primary)
            .background(Theme.surface)
            .toolbar(.hidden, for: .navigationBar)
        }
        .presentationCornerRadius(40)
    }

    private func row<Destination: View>(_ title: String, _ subtitle: String, icon: String,
                                        @ViewBuilder destination: @escaping () -> Destination) -> some View {
        NavigationLink {
            destination().environment(store)
        } label: {
            HStack(spacing: 14) {
                Image(systemName: icon)
                    .font(.system(size: scaled(18), weight: .medium))
                    .foregroundStyle(Theme.primary)
                    .frame(width: 30)
                    .padding(.leading, 18)
                    .accessibilityHidden(true)
                SettingsRow(title: title, subtitle: subtitle).padding(.leading, -18)
            }
        }
        .buttonStyle(.plain)
    }
}

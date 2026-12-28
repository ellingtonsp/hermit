import SwiftUI

/// Shown once after an update: the hermit, and what this build added, each with its own glyph.
struct WhatsNewView: View {
    let releases: [WhatsNew.Release]
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = false

    private var items: [WhatsNew.Item] { releases.flatMap(\.items) }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(spacing: 26) {
                    VStack(spacing: 12) {
                        Image("HermitMark")
                            .resizable()
                            .frame(width: 84, height: 84)
                            .foregroundStyle(Theme.primary)
                            .background { Circle().fill(Color.accentColor.opacity(0.18)).blur(radius: 26).scaleEffect(1.4) }
                            .scaleEffect(shown ? 1 : 0.6)
                            .opacity(shown ? 1 : 0)
                            .accessibilityHidden(true)
                        Text("What's New").font(.system(size: scaled(30), weight: .bold))
                        if let build = releases.first?.build {
                            Text("Hermit · Build \(build)").font(.system(size: scaled(15))).foregroundStyle(Theme.secondary)
                        }
                    }
                    .padding(.top, 36)
                    VStack(alignment: .leading, spacing: 22) {
                        ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                            HStack(alignment: .top, spacing: 16) {
                                Image(systemName: item.symbol)
                                    .symbolRenderingMode(.hierarchical)
                                    .font(.system(size: scaled(22), weight: .semibold))
                                    .foregroundStyle(item.tint)
                                    .frame(width: 48, height: 48)
                                    .background(item.tint.opacity(0.16), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                                    .accessibilityHidden(true)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(item.title).font(.system(size: scaled(17), weight: .semibold))
                                    Text(item.text).font(.system(size: scaled(15))).foregroundStyle(Theme.secondary)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                            .opacity(shown ? 1 : 0)
                            .offset(y: shown ? 0 : 14)
                            .motion(.spring(duration: 0.5).delay(0.15 + Double(index) * 0.06), value: shown)
                        }
                    }
                    .padding(.horizontal, 28)
                }
                .padding(.bottom, 24)
            }
            Button {
                WhatsNew.markSeen()
                dismiss()
            } label: {
                Text("Continue")
                    .font(.system(size: scaled(17), weight: .semibold))
                    .foregroundStyle(Theme.pillText)
                    .frame(maxWidth: .infinity)
                    .frame(height: 54)
                    .background(Theme.pill, in: Capsule())
            }
            .buttonStyle(.pressable(0.98))
            .padding(.horizontal, 24)
            .padding(.bottom, 16)
        }
        .frame(maxWidth: 560)
        // A sheet on a Mac or iPad is wider than that, and the color has to reach its edges.
        .frame(maxWidth: .infinity)
        .foregroundStyle(Theme.primary)
        .background(Theme.surface.ignoresSafeArea())
        .onAppear { withAnimation(reduceMotion ? nil : .spring(duration: 0.6, bounce: 0.35)) { shown = true } }
        .onDisappear { WhatsNew.markSeen() }
    }
}

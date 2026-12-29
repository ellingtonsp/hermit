import SwiftUI

/// The first thing anyone sees: what Hermit is for, then one question, whether they already have Hermes.
struct FirstScreenView: View {
    @Environment(AppStore.self) private var store
    @AppStorage("setup.step") private var setupStep = 0
    @State private var page: Page = Self.start

    enum Page { case hello, setup, connect }

    private static var start: Page {
        #if DEBUG
        if ProcessInfo.processInfo.environment["HERMES_QUICKSTART"] != nil { return .setup }
        #endif
        return .hello
    }

    var body: some View {
        Group {
            switch page {
            case .hello: hello
            case .setup:
                HermesSetupView(step: $setupStep, back: { page = .hello }, done: { page = .connect })
            case .connect:
                PairView(back: { page = setupStep > 0 ? .setup : .hello }, fromSetup: setupStep > 0)
            }
        }
        .foregroundStyle(Theme.primary)
        .background(Theme.background.ignoresSafeArea())
    }

    private var hello: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                VStack(alignment: .leading, spacing: 12) {
                    Image("HermitMark")
                        .resizable()
                        .frame(width: 72, height: 72)
                        .background { Circle().fill(Color.accentColor.opacity(0.18)).blur(radius: 24).scaleEffect(1.4) }
                        .accessibilityLabel("Hermit")
                    Text(LoopStage.headline).font(.system(size: scaled(32), weight: .bold))
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                    Text(LoopStage.promise).font(.system(size: scaled(17))).foregroundStyle(Theme.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                LoopList()
                Text("Hermit is the app for Hermes, an AI agent that runs on your own computer.")
                    .font(.system(size: scaled(14))).foregroundStyle(Theme.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                IndependentNote()
            }
            .padding(.horizontal, 24)
            .padding(.top, 28)
            .padding(.bottom, 16)
            .frame(maxWidth: 520)
            .frame(maxWidth: .infinity)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 10) {
                PillButton(title: "I Have Hermes") {
                    setupStep = 0
                    page = .connect
                }
                PillButton(title: setupStep > 0 ? "Continue Setting Up" : "I'm New Here", quiet: true) { page = .setup }
                Button("Try a Demo") { store.enterDemo() }
                    .font(.system(size: scaled(15), weight: .medium))
                    .foregroundStyle(Theme.secondary)
                    .frame(minHeight: 36)
            }
            .padding(.horizontal, 24)
            .padding(.top, 12)
            .padding(.bottom, 8)
            .frame(maxWidth: 520)
            .frame(maxWidth: .infinity)
            .background(Theme.background)
        }
    }
}

/// The loop in four lines.
struct LoopList: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            ForEach(LoopStage.all) { stage in
                HStack(alignment: .top, spacing: 14) {
                    Image(systemName: stage.symbol)
                        .font(.system(size: scaled(17), weight: .semibold))
                        .foregroundStyle(Color.accentColor)
                        .frame(width: 40, height: 40)
                        .background(Color.accentColor.opacity(0.14), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(stage.title).font(.system(size: scaled(17), weight: .semibold))
                        Text(stage.text).font(.system(size: scaled(15))).foregroundStyle(Theme.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .accessibilityElement(children: .combine)
            }
        }
    }
}

struct PillButton: View {
    let title: String
    var quiet = false
    var working = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Group {
                if working { ProgressView().tint(quiet ? Theme.primary : Theme.pillText) } else { Text(title) }
            }
            .font(.system(size: scaled(17), weight: .semibold))
            .foregroundStyle(quiet ? Theme.primary : Theme.pillText)
            .frame(maxWidth: .infinity)
            .frame(minHeight: 52)
            .background(quiet ? Theme.fill : Theme.pill, in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.pressable(0.98))
        .disabled(working)
    }
}

/// From nothing to a paired Hermes, one thing at a time. The step is kept, since the work happens on another
/// computer and the app may be closed meanwhile.
struct HermesSetupView: View {
    @Binding var step: Int
    let back: () -> Void
    let done: () -> Void

    static let count = 4

    /// The steps count from 1, so 0 means it was never started.
    private var current: Int { min(max(step, 1), Self.count) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    GlassCircleButton(systemName: "chevron.left", label: "Back") {
                        if current == 1 {
                            step = 0
                            back()
                        } else {
                            step = current - 1
                        }
                    }
                    Spacer()
                    Text("Step \(current) of \(Self.count)").font(.system(size: scaled(14), weight: .medium)).foregroundStyle(Theme.secondary)
                }
                Group {
                    switch current {
                    case 1:
                        heading("Pick a computer", "Hermes lives on a Mac or a Linux computer of yours. One that stays on is best, like a Mac mini on a shelf. A laptop works while it's awake.")
                    case 2:
                        heading("Let them reach each other", "Install Tailscale on that computer and on this \(Device.name), and sign in to the same account on both. It's a free private network, so Hermit can reach home from anywhere.")
                        if let url = URL(string: "https://tailscale.com/download") {
                            Link(destination: url) { Label("Get Tailscale", systemImage: "arrow.up.right") }
                                .font(.system(size: scaled(16), weight: .semibold))
                                .foregroundStyle(Color.accentColor)
                        }
                    case 3:
                        heading("Install Hermes", "On the computer, open Terminal, paste this and press Return. It walks you through choosing a model.")
                        CommandBox(command: HermesSetup.installCommand)
                        note
                    default:
                        heading("Connect Hermit", "When Hermes is ready, paste this in the same window. It asks before each change, then shows an address and a code for the next screen.")
                        CommandBox(command: HermesSetup.bridgeCommand)
                        note
                    }
                }
                if current >= 3, let docs = URL(string: "https://hermes-agent.nousresearch.com/docs") {
                    Link(destination: docs) { Label("Hermes documentation", systemImage: "book") }
                        .font(.system(size: scaled(15), weight: .medium))
                        .foregroundStyle(Theme.secondary)
                }
            }
            .padding(24)
            .frame(maxWidth: 520)
            .frame(maxWidth: .infinity)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            PillButton(title: ["I Have One", "Both Are Signed In", "Hermes Is Installed", "I Have the Code"][current - 1]) {
                if current == Self.count { done() } else { step = current + 1 }
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 12)
            .frame(maxWidth: 520)
            .frame(maxWidth: .infinity)
            .background(Theme.background)
        }
        .onAppear { if step < 1 { step = 1 } }
    }

    private func heading(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.system(size: scaled(28), weight: .bold)).accessibilityAddTraits(.isHeader)
            Text(text).font(.system(size: scaled(17))).foregroundStyle(Theme.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var note: some View {
        Text("AirDrop it, or send it to yourself. If both use the same Apple Account, copying here lets you paste there.")
            .font(.system(size: scaled(13))).foregroundStyle(Theme.tertiary)
            .fixedSize(horizontal: false, vertical: true)
    }
}

import SwiftUI

/// Small moments of play: a burst when something's done, a hop when a reply lands, a hermit when
/// you're all caught up. They only appear at those moments, never in the way, and follow Reduce Motion
/// and the Playful touches setting.
enum Whimsy {
    static let key = "whimsy"
    static var isOn: Bool { UserDefaults.standard.object(forKey: key) as? Bool ?? true }
}

/// A quick ring of dots in the bot's color, for finishing something: a mail or text sent, an event added,
/// a checklist done. It plays once each time `trigger` changes.
struct CelebrationBurst: ViewModifier {
    let trigger: Int
    let color: Color
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(Whimsy.key) private var enabled = true
    @State private var progress = 1.0

    func body(content: Content) -> some View {
        content.overlay {
            if enabled && !reduceMotion && progress < 1 {
                ZStack {
                    ForEach(0..<12, id: \.self) { index in
                        let angle = Double(index) / 12 * 2 * .pi + Double(trigger)
                        let distance = 18 + 34 * progress
                        Circle()
                            .fill(index.isMultiple(of: 3) ? Theme.primary : color)
                            .frame(width: index.isMultiple(of: 2) ? 6 : 4)
                            .offset(x: cos(angle) * distance, y: sin(angle) * distance)
                            .opacity(1 - progress)
                    }
                }
                .allowsHitTesting(false)
            }
        }
        .onChange(of: trigger) {
            progress = 0
            withAnimation(.easeOut(duration: 0.7)) { progress = 1 }
        }
    }
}

extension View {
    func celebrate(_ trigger: Int, color: Color = Theme.primary) -> some View {
        modifier(CelebrationBurst(trigger: trigger, color: color))
    }

    /// A little hop each time `trigger` goes up, such as a new unread reply.
    func hop<T: Comparable>(on trigger: T) -> some View {
        modifier(Hop(trigger: trigger))
    }
}

private struct Hop<T: Comparable>: ViewModifier {
    let trigger: T
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(Whimsy.key) private var enabled = true
    @State private var lift = 0.0
    @State private var last: T?

    func body(content: Content) -> some View {
        content
            .offset(y: lift)
            .onChange(of: trigger) { old, new in
                guard enabled, !reduceMotion, new > old else { return }
                withAnimation(.spring(duration: 0.18, bounce: 0.2)) { lift = -7 }
                withAnimation(.spring(duration: 0.4, bounce: 0.55).delay(0.16)) { lift = 0 }
            }
    }
}

/// A bot face that breathes gently while its bot is working.
struct Breathing: ViewModifier {
    let active: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(Whimsy.key) private var enabled = true

    func body(content: Content) -> some View {
        if active && enabled && !reduceMotion {
            content.phaseAnimator([1.0, 1.06]) { view, scale in
                view.scaleEffect(scale)
            } animation: { _ in .easeInOut(duration: 1.1) }
        } else {
            content
        }
    }
}

/// The hermit, where nothing needs you: the bottom of Home, and Waiting on You. Tap it and it scuttles.
/// Places that show it check `Whimsy.isOn` first.
struct CaughtUpHermit: View {
    var lines = ["All caught up", "Nothing waiting on you", "Inbox zero. Nice.", "All quiet in the shell"]
    var size: CGFloat = 44
    /// You just cleared the last thing, so it's worth a burst and a little dance.
    var cheers = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var scuttles = 0
    @State private var bursts = 0
    @State private var shift = 0.0
    @State private var tilt = 0.0
    @State private var line = ""

    var body: some View {
        VStack(spacing: 8) {
            Image("HermitMark")
                .resizable()
                .frame(width: size, height: size)
                .foregroundStyle(Theme.tertiary)
                .offset(x: shift)
                .rotationEffect(.degrees(tilt))
                .celebrate(bursts)
                .accessibilityHidden(true)
            Text(line).font(.system(size: scaled(14))).foregroundStyle(Theme.tertiary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 28)
        .contentShape(Rectangle())
        .onTapGesture { scuttle() }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .onAppear {
            if line.isEmpty { line = lines.randomElement() ?? "" }
            guard cheers, bursts == 0 else { return }
            bursts += 1
            dance()
        }
    }

    private func scuttle() {
        Haptics.step()
        scuttles += 1
        dance()
        if scuttles.isMultiple(of: 5) { line = "Okay, okay. Back in the shell." }
    }

    private func dance() {
        guard !reduceMotion else { return }
        let steps: [(Double, Double)] = [(-10, -6), (10, 6), (-6, -4), (0, 0)]
        for (index, step) in steps.enumerated() {
            withAnimation(.spring(duration: 0.14, bounce: 0.4).delay(Double(index) * 0.11)) {
                shift = step.0
                tilt = step.1
            }
        }
    }
}

/// A quiet line for a bot's learning. A new or improved skill gets a little sparkle.
struct GrowthRow: View {
    let note: Growth
    @State private var cheers = 0

    private var special: Bool { note.kind == .learned || note.kind == .improved || note.kind == .routine }

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: note.symbol).font(.system(size: scaled(12), weight: .semibold))
                .symbolEffect(.bounce, value: cheers)
            Text(note.text).lineLimit(1)
        }
        .font(.system(size: scaled(13), weight: special ? .medium : .regular))
        .foregroundStyle(special ? Theme.secondary : Theme.tertiary)
        .frame(maxWidth: .infinity)
        .celebrate(cheers)
        .onAppear { if special { cheers += 1 } }
        .accessibilityElement(children: .combine)
    }
}

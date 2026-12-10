import UIKit

/// The app's feel. Streaming gets a faint typewriter texture, and milestones get firmer taps.
@MainActor
enum Haptics {
    private static let soft = UIImpactFeedbackGenerator(style: .soft)
    private static let light = UIImpactFeedbackGenerator(style: .light)
    private static let rigid = UIImpactFeedbackGenerator(style: .rigid)
    private static let selection = UISelectionFeedbackGenerator()
    private static var lastTick = Date.distantPast

    private static func setting(_ key: String) -> Bool {
        UserDefaults.standard.object(forKey: key) as? Bool ?? true
    }

    private static var enabled: Bool { setting("haptics") }

    /// Sending, or any button press.
    static func tap() { if enabled { light.impactOccurred() } }

    /// Moving between things: opening a chat, a new step, picking an option.
    static func step() { if enabled { selection.selectionChanged() } }

    /// One revealed word. Throttled so it reads as a texture rather than a buzz.
    static func typing() {
        guard enabled, setting("typingHaptics"), Date.now.timeIntervalSince(lastTick) > 0.07 else { return }
        lastTick = .now
        soft.impactOccurred(intensity: 0.35)
    }

    /// The first words of a reply.
    static func replyStarted() {
        guard enabled else { return }
        soft.prepare()
        soft.impactOccurred(intensity: 0.7)
    }

    /// A card landing in the chat.
    static func card() { if enabled { rigid.impactOccurred(intensity: 0.7) } }

    /// A finished reply: a small double beat.
    static func warning() {
        if enabled { UINotificationFeedbackGenerator().notificationOccurred(.warning) }
    }

    static func success() {
        guard enabled else { return }
        rigid.impactOccurred(intensity: 0.8)
        Task {
            try? await Task.sleep(for: .milliseconds(90))
            soft.impactOccurred(intensity: 1)
        }
    }
}

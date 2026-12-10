import Observation
import SwiftUI
import UIKit

/// How much bigger or smaller than usual the app's text is, from the Text size setting. Chat messages
/// take their size from the same setting, so everything grows together.
@Observable
final class TextScale: @unchecked Sendable {
    static let shared = TextScale()
    static let key = "chatTextSize"
    /// The size of message text at the usual setting, which every other size is in proportion to.
    static let usual = 17.0
    static let choices: [(name: String, size: Double)] = [("Small", 15), ("Default", 17), ("Large", 20), ("Largest", 23)]

    private(set) var factor = TextScale.saved

    private static var saved: CGFloat {
        let size = UserDefaults.standard.object(forKey: key) as? Double ?? usual
        return min(max(size / usual, 0.85), 1.4)
    }

    /// Call after the setting changes. Every view that sized its text with `scaled` then draws again,
    /// because reading `factor` while drawing is what subscribes a view to it.
    @MainActor func refresh() {
        let now = Self.saved
        if now != factor { factor = now }
        Self.styleSegments()
    }

    /// A segmented picker is UIKit's and takes its text size from here. Only pickers made afterwards
    /// follow, so `SegmentRow` makes its picker again when the size changes.
    @MainActor static func styleSegments() {
        let font = UIFont.systemFont(ofSize: scaled(13), weight: .medium)
        UISegmentedControl.appearance().setTitleTextAttributes([.font: font], for: .normal)
        UISegmentedControl.appearance().setTitleTextAttributes([.font: font], for: .selected)
    }
}

/// A font size at the owner's chosen text size. Sizes in the app are written for the usual setting.
func scaled<Size: BinaryFloatingPoint>(_ size: Size) -> CGFloat {
    (CGFloat(size) * TextScale.shared.factor * 2).rounded() / 2
}

/// The height of a pill or tile that holds a line of text, at the owner's text size. It grows half as fast
/// as the text, which keeps about the same space above and below it, and never goes under its usual size,
/// so a button is no harder to hit at Small.
func scaledHeight<Size: BinaryFloatingPoint>(_ height: Size) -> CGFloat {
    (CGFloat(height) * (1 + max(0, TextScale.shared.factor - 1) / 2)).rounded()
}

import SwiftUI
import UIKit

private extension Color {
    /// One token, two looks. Every screen uses these, so a new surface gets both modes for free.
    init(dark: UIColor, light: UIColor) {
        self.init(uiColor: UIColor { $0.userInterfaceStyle == .dark ? dark : light })
    }
}

enum Theme {
    /// The space between a screen's edge and what's on it, shared by everything in a chat so its edges line up.
    static let gutter: CGFloat = 16
    static let background = Color(dark: UIColor(red: 0.075, green: 0.075, blue: 0.08, alpha: 1),
                                  light: UIColor(red: 0.975, green: 0.975, blue: 0.98, alpha: 1))
    static let surface = Color(dark: UIColor(red: 0.135, green: 0.135, blue: 0.14, alpha: 1),
                               light: UIColor(red: 0.925, green: 0.925, blue: 0.935, alpha: 1))
    static let surfaceRaised = Color(dark: UIColor(red: 0.17, green: 0.17, blue: 0.18, alpha: 1),
                                     light: .white)
    static let userBubble = Color(dark: UIColor(red: 0.36, green: 0.36, blue: 0.37, alpha: 1),
                                  light: UIColor(red: 0.84, green: 0.84, blue: 0.86, alpha: 1))
    static let primary = Color(dark: UIColor(white: 1, alpha: 0.94), light: UIColor(white: 0.07, alpha: 0.94))
    static let secondary = Color(dark: UIColor(white: 1, alpha: 0.5), light: UIColor(white: 0, alpha: 0.55))
    static let tertiary = Color(dark: UIColor(white: 1, alpha: 0.32), light: UIColor(white: 0, alpha: 0.38))
    static let hairline = Color(dark: UIColor(white: 1, alpha: 0.09), light: UIColor(white: 0, alpha: 0.09))
    /// Quiet fill behind small controls.
    static let fill = Color(dark: UIColor(white: 1, alpha: 0.08), light: UIColor(white: 0, alpha: 0.06))
    static let codeFill = Color(dark: UIColor(white: 0, alpha: 0.3), light: UIColor(white: 0, alpha: 0.05))
    /// The strongest button on a screen, and the text on it.
    static let pill = Color(dark: .white, light: UIColor(white: 0.08, alpha: 1))
    static let pillText = Color(dark: .black, light: .white)
    static let danger = Color(red: 0.85, green: 0.36, blue: 0.37)
}

extension View {
    /// Liquid Glass on iOS 26+, a material fallback on iOS 18.
    @ViewBuilder
    func glass<S: Shape>(_ shape: S) -> some View {
        if #available(iOS 26.0, *) {
            self.glassEffect(.regular, in: shape)
        } else {
            self.background(.ultraThinMaterial, in: shape)
                .overlay(shape.stroke(Theme.hairline, lineWidth: 0.5))
        }
    }

    func card(radius: CGFloat = 26) -> some View {
        self.background(Theme.surface, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).stroke(Theme.hairline, lineWidth: 1))
    }
}

/// 44pt circular glass control used in every floating header.
struct GlassCircleButton: View {
    let systemName: String
    var label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: scaled(18), weight: .medium))
                .foregroundStyle(Theme.primary)
                .frame(width: 46, height: 46)
                .contentShape(Circle())
                .glass(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

struct RowChevron: View {
    var body: some View {
        Image(systemName: "chevron.right")
            .font(.system(size: scaled(14), weight: .semibold))
            .foregroundStyle(Theme.secondary)
    }
}

extension Date {
    /// "3:31 PM", "Wednesday", or "Oct 2" for list rows.
    var listLabel: String {
        let calendar = Calendar.current
        if calendar.isDateInToday(self) { return formatted(date: .omitted, time: .shortened) }
        if let days = calendar.dateComponents([.day], from: self, to: .now).day, days < 7 {
            return formatted(.dateTime.weekday(.wide))
        }
        return formatted(.dateTime.month(.abbreviated).day())
    }

    /// "Today 3:22 PM" or "Wednesday 8:22 AM" for transcript separators.
    var separatorLabel: String {
        let time = formatted(date: .omitted, time: .shortened)
        let calendar = Calendar.current
        if calendar.isDateInToday(self) { return "Today \(time)" }
        if calendar.isDateInYesterday(self) { return "Yesterday \(time)" }
        if let days = calendar.dateComponents([.day], from: self, to: .now).day, days < 7 {
            return "\(formatted(.dateTime.weekday(.wide))) \(time)"
        }
        return "\(formatted(.dateTime.month(.abbreviated).day())) \(time)"
    }
}

/// A filled button whose label can be read. The system's prominent style fills with the app's tint, which is
/// near white in the dark, and draws the label in white on top of it.
struct ProminentButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: scaled(15), weight: .semibold))
            .foregroundStyle(Theme.pillText)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(Theme.pill, in: Capsule())
            .opacity(!isEnabled ? 0.4 : configuration.isPressed ? 0.7 : 1)
            .contentShape(Capsule())
    }
}

extension ButtonStyle where Self == ProminentButtonStyle {
    static var prominent: ProminentButtonStyle { ProminentButtonStyle() }
}

import LocalAuthentication
import Observation
import SwiftUI

enum Appearance: String, CaseIterable {
    case system, light, dark

    var title: String { rawValue.capitalized }

    var scheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }
}

/// Face ID gate for chats that often hold private material.
@MainActor
@Observable
final class AppLock {
    private(set) var isLocked = false

    var isEnabled: Bool { UserDefaults.standard.bool(forKey: "appLock") }

    func lock() {
        if isEnabled { isLocked = true }
    }

    func unlock() async {
        // Falls back to the passcode, so a failed Face ID can't lock anyone out.
        let context = LAContext()
        let passed = (try? await context.evaluatePolicy(.deviceOwnerAuthentication,
                                                        localizedReason: "Unlock your chats")) ?? false
        if passed { isLocked = false }
    }
}

struct LockView: View {
    let lock: AppLock

    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()
            if lock.isLocked {
                VStack(spacing: 18) {
                    BotAvatar(shape: .drop, color: .white, size: 72)
                    Button("Unlock") { Task { await lock.unlock() } }
                        .font(.system(size: scaled(17), weight: .medium))
                        .foregroundStyle(Theme.pillText)
                        .padding(.horizontal, 28)
                        .frame(height: 46)
                        .background(Theme.pill, in: Capsule())
                }
                .task { await lock.unlock() }
            }
        }
    }
}

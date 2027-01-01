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
    /// Asked once each time it locks. The Face ID prompt itself makes the app inactive and then active again,
    /// so asking at every return would ask forever after a Cancel. The Unlock button asks again.
    @ObservationIgnored private var asked = false
    /// Counts locks, so an answer to an earlier prompt can't open a later one.
    @ObservationIgnored private var round = 0
    @ObservationIgnored private let check: @MainActor () async -> Bool

    init(check: @escaping @MainActor () async -> Bool = AppLock.passes) { self.check = check }

    var isEnabled: Bool { Self.isOn }
    /// Whether the lock is switched on, for what runs with no screen to put a lock over, such as Siri.
    nonisolated static var isOn: Bool { UserDefaults.standard.bool(forKey: "appLock") }

    func lock() {
        guard isEnabled else { return }
        isLocked = true
        asked = false
        round += 1
    }

    /// The first ask after locking, once the app is in front.
    func ask() async {
        guard isLocked, !asked else { return }
        await unlock()
    }

    func unlock() async {
        asked = true
        let current = round
        if await check(), current == round { isLocked = false }
    }

    /// Falls back to the passcode, so a failed Face ID can't lock anyone out.
    private static func passes() async -> Bool {
        (try? await LAContext().evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "Unlock your chats")) ?? false
    }

    /// Whether the app is hidden. On a phone or iPad that's also whenever it isn't in front, which hides the
    /// chats in the app switcher. A Mac window is "inactive" whenever another app is in front, and covering it
    /// then hid a chat the owner was reading beside their work.
    nonisolated static func covers(locked: Bool, enabled: Bool, active: Bool, isMac: Bool) -> Bool {
        locked || (enabled && !active && !isMac)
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
            }
        }
        .tint(Theme.primary)
    }
}

/// The lock on iPhone and iPad, in windows of its own. Sheets and full-screen covers are drawn over the app's
/// own view, so a lock drawn there left Settings, a file or the terminal in plain sight.
@MainActor
final class LockWindows {
    static let shared = LockWindows()
    private var windows: [ObjectIdentifier: UIWindow] = [:]
    /// The window each lock took the keyboard from, to give it back.
    private var typing: [ObjectIdentifier: UIWindow] = [:]
    private var lock: AppLock?
    private var covered = false
    private var watching = false

    func show(_ covered: Bool, lock: AppLock) {
        self.covered = covered
        self.lock = lock
        if !watching {
            watching = true
            // An iPad can open another window while the app is locked.
            for name in [UIScene.willConnectNotification, UIScene.didActivateNotification, UIScene.didDisconnectNotification] {
                NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { _ in
                    MainActor.assumeIsolated { LockWindows.shared.place() }
                }
            }
        }
        place()
    }

    private func place() {
        guard let lock else { return }
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let present = Set(scenes.map(ObjectIdentifier.init))
        windows = windows.filter { present.contains($0.key) }
        typing = typing.filter { present.contains($0.key) }
        for scene in scenes where scene.session.role == .windowApplication {
            let id = ObjectIdentifier(scene)
            guard covered else {
                if let window = windows[id], !window.isHidden {
                    window.isHidden = true
                    typing.removeValue(forKey: id)?.makeKey()
                }
                continue
            }
            let window = windows[id] ?? make(in: scene, lock: lock)
            windows[id] = window
            let style = Appearance(rawValue: UserDefaults.standard.string(forKey: "appearance") ?? "")
            window.overrideUserInterfaceStyle = style == .dark ? .dark : style == .light ? .light : .unspecified
            window.isHidden = false
            // Only once locked. A moment away, such as pulling down Control Center, keeps the keyboard up.
            guard lock.isLocked, !window.isKeyWindow else { continue }
            if let key = scene.windows.first(where: \.isKeyWindow) {
                key.endEditing(true)
                typing[id] = key
            }
            window.makeKey()
        }
    }

    private func make(in scene: UIWindowScene, lock: AppLock) -> UIWindow {
        let window = UIWindow(windowScene: scene)
        // Over sheets, alerts and the bot browser's small picture.
        window.windowLevel = .alert + 1
        let host = UIHostingController(rootView: LockView(lock: lock))
        host.view.accessibilityViewIsModal = true
        window.rootViewController = host
        return window
    }
}

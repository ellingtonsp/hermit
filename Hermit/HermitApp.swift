import SwiftUI

@main
struct HermitApp: App {
    @UIApplicationDelegateAdaptor(PushManager.self) private var pushManager
    @State private var store = AppStore.shared
    @State private var lock = AppLock()
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("appearance") private var appearance = Appearance.system

    var body: some Scene {
        WindowGroup {
            Group {
                if store.isPaired {
                    HomeView()
                } else {
                    PairView()
                }
            }
            .environment(store)
            // A reverse proxy in front of the server answered with its sign-in page.
            .sheet(isPresented: Binding(get: { ProxyAuth.shared.pending != nil && !ProxyAuth.shared.shownHere },
                                         set: { if !$0, !ProxyAuth.shared.shownHere { ProxyAuth.shared.pending = nil } })) {
                if let server = ProxyAuth.shared.pending { ProxySignInView(server: server).environment(store) }
            }
            .onOpenURL { url in
                // From a Live Activity: hermit://chat/<profile>
                if url.host() == "chat", let profile = url.pathComponents.last { store.pendingProfile = profile }
            }
            .environment(\.openURL, AppLinks.action)
            .preferredColorScheme(appearance.scheme)
            .tint(Theme.primary)
            // On a phone the cover hides the chats in the app switcher. A Mac window is "inactive" whenever
            // another app is in front, and covering it then hid a chat the owner was reading beside their work.
            .overlay { if lock.isLocked || (lock.isEnabled && scenePhase != .active && !Device.isMac) { LockView(lock: lock) } }
            .onChange(of: scenePhase) { _, phase in
                if phase == .background { lock.lock() }
            }
            // The bot browser's small picture is in a window of its own, over this one, so it's told to hide.
            .onChange(of: lock.isLocked || (lock.isEnabled && scenePhase != .active && !Device.isMac), initial: true) { _, covered in
                BrowserPiP.shared.covered = covered
            }
            .task { lock.lock() }
            .task { MacDesktop.setUp() }
            .task { TextScale.styleSegments() }
        }
        .commands {
            CommandGroup(replacing: .appSettings) {
                Button("Settings…") { store.wantsSettings = true }
                    .keyboardShortcut(",", modifiers: .command)
                    .disabled(!store.isPaired)
            }
        }
    }
}

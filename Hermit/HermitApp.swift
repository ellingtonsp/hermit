import SwiftUI

@main
struct HermitApp: App {
    @UIApplicationDelegateAdaptor(PushManager.self) private var pushManager
    @State private var store = AppStore.shared
    @State private var lock = AppLock()
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("appearance") private var appearance = Appearance.system
    @AppStorage("appLock") private var lockOn = false

    private var covered: Bool {
        AppLock.covers(locked: lock.isLocked, enabled: lock.isEnabled, active: scenePhase == .active, isMac: Device.isMac)
    }

    var body: some Scene {
        WindowGroup {
            Group {
                if store.isPaired {
                    HomeView()
                } else {
                    FirstScreenView()
                }
            }
            .environment(store)
            // A reverse proxy in front of the server answered with its sign-in page.
            .sheet(isPresented: Binding(get: { ProxyAuth.shared.pending != nil && !ProxyAuth.shared.shownHere },
                                         set: { if !$0, !ProxyAuth.shared.shownHere { ProxyAuth.shared.pending = nil } })) {
                if let server = ProxyAuth.shared.pending { ProxySignInView(server: server).environment(store) }
            }
            .onOpenURL { url in
                // From a Live Activity, with the session it's for, or a widget: hermit://chat/<profile>?session=<id>
                // From a widget: hermit://dictate/<profile> or hermit://call/<profile>
                if url.host() == "chat", let profile = url.pathComponents.last {
                    let session = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "session" }?.value
                    store.pendingOpen = ChatOpening(profile: profile, session: session)
                }
                if let action = BotAction(rawValue: url.host() ?? ""), let profile = url.pathComponents.last {
                    store.act(action, profile: profile)
                }
            }
            .environment(\.openURL, AppLinks.action)
            .preferredColorScheme(appearance.scheme)
            .tint(Theme.primary)
            // On iPhone and iPad the lock has windows of its own, over any sheet. This stays under them, for the
            // moment before they're up.
            .overlay {
                if covered { if Device.isMac { LockView(lock: lock) } else { Theme.background.ignoresSafeArea() } }
            }
            .onChange(of: scenePhase) { _, phase in
                if phase == .background { lock.lock() }
                // A control's tap opens the app and leaves what it was for.
                if phase == .active { store.takeBotAction() }
            }
            .onChange(of: covered, initial: true) { _, covered in
                // The bot browser's small picture is in a window of its own, over this one, so it's told to hide.
                BrowserPiP.shared.covered = covered
                if !Device.isMac { LockWindows.shared.show(covered, lock: lock) }
            }
            // Locked while already covered: the lock's window takes the keyboard, and asks once it's in front.
            .onChange(of: lock.isLocked && scenePhase == .active, initial: true) { _, asks in
                if !Device.isMac, lock.isLocked { LockWindows.shared.show(true, lock: lock) }
                if asks { Task { await lock.ask() } }
            }
            .onChange(of: lockOn, initial: true) {
                store.lockChanged()
                store.wrist.lockChanged(store)
            }
            .task { lock.lock() }
            .task { MacDesktop.setUp() }
            .macUpdates()
            .opensHermesPage()
            .task { TextScale.styleSegments() }
        }
        .commands {
            CommandGroup(replacing: .appSettings) {
                Button("Settings…") { store.wantsSettings = true }
                    .keyboardShortcut(",", modifiers: .command)
                    .disabled(!store.isPaired || LiveFocus.shared.taken)
            }
            #if targetEnvironment(macCatalyst)
            CommandGroup(after: .appInfo) {
                // Hermit Dev can't install the published app, which is Hermit itself under another ID.
                if !AppIdentity.isDev { Button("Check for Updates…") { Task { await MacUpdater.shared.ask() } } }
            }
            #endif
        }
    }
}

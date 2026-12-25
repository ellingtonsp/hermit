import SwiftUI
import UIKit

/// The bot browser as a small live picture that floats over the app, and over the phone's other apps as the
/// system's picture in picture. It shows when the live view is shrunk, and by itself beside a chat while that
/// chat's bot is on a page. Watch only: a tap opens the live view, which is where the page is used.
/// See docs/BOT-BROWSER.md, "Picture in picture".
@MainActor
final class BrowserPiP {
    static let shared = BrowserPiP()

    /// Shows by itself while a bot browses. On unless turned off.
    static let autoKey = "botBrowser.autoTile"
    /// Stays up over other apps when Hermit is left. On unless turned off.
    static let outsideKey = "botBrowser.systemPiP"

    static func isOn(_ key: String) -> Bool { UserDefaults.standard.object(forKey: key) as? Bool ?? true }

    private(set) var tab: String?
    /// The bot the picture came up for by itself, which closes it again when that bot is done.
    private(set) var watching: String?
    private var stream: Task<Void, Never>?
    private var finding: Task<Void, Never>?
    private var closing: Task<Void, Never>?
    /// Bots whose picture was closed by hand, left alone until their turn ends.
    private var closedByHand: Set<String> = []
    private var fullViews = 0
    private var controller: BrowserTileController?
    private var window: BrowserTileWindow?

    /// The app is locked or hidden for the app switcher, so nothing of a page may show.
    var covered = false { didSet { if covered != oldValue { place() } } }

    private var available: Bool {
        Self.forced || (UserDefaults.standard.bool(forKey: Integrations.botBrowser) && AppIdentity.isDev && !AppStore.shared.isDemo)
    }

    // MARK: Showing

    /// Shows this tab's picture. `watching` names the bot it came up for, when it came up by itself.
    func show(tab: String, watching bot: String? = nil) {
        guard available else { return }
        closing?.cancel()
        finding?.cancel()
        self.tab = tab
        watching = bot
        let controller = tile()
        controller.appear()
        place()
        stream?.cancel()
        stream = Task { [weak self] in await self?.run(tab: tab) }
    }

    /// Takes the picture down. By hand, a bot's picture stays down until its turn ends.
    func close(byHand: Bool = false) {
        if byHand, let watching { closedByHand.insert(watching) }
        closing?.cancel()
        finding?.cancel()
        stream?.cancel()
        stream = nil
        tab = nil
        watching = nil
        controller?.disappear { [weak self] in self?.place() }
    }

    /// The live view on the tab shown, over whatever is up.
    func expand() {
        guard let tab, let controller else { return }
        window?.makeKey()
        controller.open(tab: tab)
    }

    /// The live view is up somewhere, so the small picture of the same browser steps aside.
    func fullViewOpened() {
        fullViews += 1
        if tab != nil { close() }
    }

    func fullViewClosed() {
        fullViews = max(0, fullViews - 1)
        // After the view has gone, so the window isn't taken from under it.
        Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(450))
            self?.place()
        }
    }

    /// The live view opened from the picture has closed.
    func liveViewGone() { place() }

    // MARK: By itself, while a bot browses

    /// A bot in an open chat took a step in a browser. If it's on the bot browser, its page comes up small.
    func botBrowsing(profile: String, hint: String?) {
        guard available, Self.isOn(Self.autoKey), fullViews == 0, !covered, !closedByHand.contains(profile) else { return }
        if watching == profile { closing?.cancel() }
        guard tab == nil, finding == nil, let api = AppStore.shared.bridgeAPI else { return }
        finding = Task { [weak self] in
            defer { self?.finding = nil }
            // Only a bot set to the bot browser: any other has a Chrome of its own, which isn't in these tabs.
            guard let first = try? await api.browserState(), first.bots?.contains(profile) == true else { return }
            var found = BrowserTile.pick(tabs: first.tabs, before: [], hint: hint)
            // A step that opens a page takes a moment to show as a tab that's new or has moved.
            for _ in 0..<3 where found == nil {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled, let now = try? await api.browserTabs() else { return }
                found = BrowserTile.pick(tabs: now, before: first.tabs, hint: hint)
            }
            guard !Task.isCancelled, let self, self.tab == nil, self.fullViews == 0,
                  let tab = found ?? first.tabs.first?.id else { return }
            self.show(tab: tab, watching: profile)
        }
    }

    /// The bot's turn ended. A picture that came up for it goes a moment later.
    func botFinished(profile: String) {
        closedByHand.remove(profile)
        guard watching == profile else { return }
        closing?.cancel()
        closing = Task { [weak self] in
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled, let self, self.watching == profile else { return }
            self.close()
        }
    }

    // MARK: The picture

    private func run(tab: String) async {
        guard let api = AppStore.shared.bridgeAPI else { return close() }
        var seq = 0
        var checked = Date.distantPast
        var failures = 0
        while !Task.isCancelled {
            if Date.now.timeIntervalSince(checked) > 3 {
                checked = .now
                if let tabs = try? await api.browserTabs() {
                    guard !Task.isCancelled else { return }
                    guard let shown = tabs.first(where: { $0.id == tab }) else {
                        // A pop-up or a link took the page to a new tab: follow it, as the live view does.
                        if let next = tabs.last(where: { $0.opener == tab }) { return show(tab: next.id, watching: watching) }
                        return close()
                    }
                    controller?.tile.caption = BrowserTile.label(for: shown.url)
                }
            }
            do {
                if let frame = try await api.browserFrame(tab: tab, after: seq) {
                    seq = frame.seq
                    let picture = await BrowserPicture.make(frame.jpeg, video: controller?.video.wanted == true)
                    guard !Task.isCancelled else { return }
                    if let picture { controller?.show(picture) }
                }
                failures = 0
            } catch {
                if Task.isCancelled { return }
                failures += 1
                // The browser has stopped or the Mac is out of reach: a frozen picture would pass for a live one.
                if failures >= 4 { return close() }
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }

    // MARK: The window

    private func tile() -> BrowserTileController {
        if let controller, window?.windowScene?.activationState != .unattached { return controller }
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let made = BrowserTileController()
        if let scene = scenes.first(where: { $0.activationState == .foregroundActive }) ?? scenes.first {
            let window = BrowserTileWindow(windowScene: scene)
            // Over the app's own window and whatever it presents, under alerts.
            window.windowLevel = .normal + 1
            window.backgroundColor = .clear
            window.rootViewController = made
            self.window = window
        }
        controller = made
        return made
    }

    /// The window is up only while it has something to show, and never over a locked app.
    private func place() {
        guard let window, let controller else { return }
        let presenting = controller.presentedViewController != nil
        let wanted = !covered && (tab != nil || presenting || controller.video.isActive)
        if let style = Appearance(rawValue: UserDefaults.standard.string(forKey: "appearance") ?? "") {
            window.overrideUserInterfaceStyle = style == .dark ? .dark : style == .light ? .light : .unspecified
        }
        if window.isHidden == wanted { window.isHidden = !wanted }
        // The keyboard and the app's own presenting go back to the app's window.
        if !presenting, window.isKeyWindow {
            window.windowScene?.windows.first { $0 !== window && !$0.isHidden }?.makeKey()
        }
    }

    #if DEBUG
    /// `HERMES_SCREEN=browser-pip` shows the first tab's picture at launch, and `HERMES_BROWSER_PIP=1` lets a
    /// bot's browsing bring it up, both without Bot browser on or a Hermit Dev build.
    static let forced = ProcessInfo.processInfo.environment["HERMES_SCREEN"] == "browser-pip"
        || ProcessInfo.processInfo.environment["HERMES_BROWSER_PIP"] != nil

    func showFirstTab() {
        Task {
            guard let tabs = try? await AppStore.shared.bridgeAPI?.browserTabs(), let first = tabs.first else { return }
            show(tab: first.id)
        }
    }
    #else
    static let forced = false
    #endif
}

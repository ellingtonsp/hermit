import SwiftUI
import UIKit

extension EnvironmentValues {
    /// Whose files the text on this screen is talking about. A name like `notes/plan.md` only means
    /// something inside one bot's folder, so a screen that knows its bot says so here.
    @Entry var fileBot: Bot? = nil
}

/// Shows a file a bot mentioned, from wherever its name was tapped. It's put on top of whatever is
/// showing, sheets included, so no screen has to carry a sheet of its own for it.
@MainActor
enum FilePresenter {
    static func show(_ path: String, bot: Bot?) {
        let store = AppStore.shared
        guard Integrations.isOn(Integrations.files) else { return }
        // With no bot to say whose folder it's in, only a full path can be found. Any paired bot's
        // connection can fetch one of those.
        guard let bot = bot ?? (FileLinks.isFull(path) ? store.bots.first(where: \.usesBotChat) ?? store.bots.first : nil) else { return }
        present(LinkedFile(path: path), bot: bot)
    }

    /// One of a message's pictures, opened full screen with the rest to swipe through.
    static func show(_ refs: [MediaRef], at index: Int, bot: Bot?) {
        switch MediaViewing.opening(refs, tapped: index, state: { MediaSizes.shared.state($0.id) }) {
        case .viewer(let shown, let start): view(shown, start: start)
        case .file(let item): show(item, bot: bot)
        case .load(let url): PictureGate.allow(url)
        case nil: break
        }
    }

    static func view(_ refs: [MediaRef], start: Int) {
        guard let top = topScreen() else { return }
        // Each picture opens out of its own tile and closes back into it, if that tile is still on screen.
        view(refs.map(ViewedPicture.media), start: start) { [weak root = top.view] index in
            MediaTileView.showing(refs[index], under: root)?.origin
        }
    }

    /// The viewer over whatever is showing. It brings itself in and takes itself out, so nothing is animated here.
    static func view(_ pictures: [ViewedPicture], start: Int, origin: @escaping (Int) -> MediaViewerController.Origin?) {
        guard let top = topScreen(), !pictures.isEmpty else { return }
        Haptics.step()
        top.present(MediaViewerController(pictures: pictures, start: start, origin: origin), animated: false)
    }

    /// A picture that can't be shown, opened as a file, which says why. One from the Mac is a file like any
    /// other; one from the web is fetched from where it lives.
    static func show(_ item: MessageMedia.Item, bot: Bot?) {
        switch item.source {
        case .path(let path): show(path, bot: bot)
        case .remote(let url): present(LinkedFile(remote: url), bot: bot)
        }
    }

    private static func present(_ file: LinkedFile, bot: Bot?) {
        let store = AppStore.shared
        guard let top = topScreen() else { return }
        Haptics.step()
        let viewer = LinkedFileView(file: file, bot: bot)
            .environment(store)
            .environment(\.fileBot, bot)
            .environment(\.openURL, AppLinks.action)
            .tint(Theme.primary)
        top.present(UIHostingController(rootView: viewer), animated: true)
    }

    /// Closes what's still over the app's own screen: a file, or a sheet some other screen put up, such as a
    /// chat's history or a page with the bot browser open. After a moment, so sheets already told to close go first.
    static func closeAll() {
        Task {
            try? await Task.sleep(for: .milliseconds(50))
            for scene in UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }) {
                // The browser's small picture has a window of its own, whose live view closes too.
                for window in scene.windows {
                    guard let root = window.rootViewController, let shown = root.presentedViewController, !shown.isBeingDismissed else { continue }
                    root.dismiss(animated: true)
                }
            }
        }
    }

    private static func topScreen() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let scene = scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
        var top = scene?.keyWindow?.rootViewController
        while let next = top?.presentedViewController, !next.isBeingDismissed { top = next }
        return top
    }
}

/// Makes the file names in a piece of bot text open, in the folder of the bot the screen belongs to.
/// Every other link goes on to whatever handles links there.
struct OpensFileLinks: ViewModifier {
    @Environment(\.fileBot) private var bot
    @Environment(\.openURL) private var openURL

    func body(content: Content) -> some View {
        content.environment(\.openURL, OpenURLAction { url in
            guard let path = FileLinks.path(from: url) else {
                openURL(url)
                return .handled
            }
            FilePresenter.show(path, bot: bot)
            return .handled
        })
    }
}

import UIKit

/// What a Mac expects of a window that an iPad app doesn't give it: no title over the content, a sensible
/// smallest size, and Esc closing whatever is open on top.
@MainActor
enum MacDesktop {
    private static var watcher: Timer?

    static func setUp() {
        #if targetEnvironment(macCatalyst)
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
            // The header draws its own name, so the window's would sit on top of the chat.
            scene.titlebar?.titleVisibility = .hidden
            scene.titlebar?.toolbar = nil
            scene.sizeRestrictions?.minimumSize = CGSize(width: 420, height: 520)
            #if DEBUG
            // HERMES_WINDOW=900x700 holds the window at that size, to check layouts.
            let parts = (ProcessInfo.processInfo.environment["HERMES_WINDOW"] ?? "").split(separator: "x").compactMap { Double($0) }
            if parts.count == 2 {
                scene.sizeRestrictions?.minimumSize = CGSize(width: parts[0], height: parts[1])
                scene.sizeRestrictions?.maximumSize = CGSize(width: parts[0], height: parts[1])
            }
            #endif
        }
        guard watcher == nil else { return }
        // UIKit has no moment to hook when something is presented, and a key command has to belong to the
        // screen on top. So the top screen is checked twice a second, which costs nothing measurable.
        watcher = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { _ in
            Task { @MainActor in giveEscapeToTopScreen() }
        }
        #endif
    }

    private static func giveEscapeToTopScreen() {
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
            guard let root = scene.keyWindow?.rootViewController, var top = root.presentedViewController else { continue }
            while let next = top.presentedViewController { top = next }
            let has = top.keyCommands?.contains { $0.action == #selector(UIViewController.closeOnEscape) } ?? false
            if !has {
                top.addKeyCommand(UIKeyCommand(input: UIKeyCommand.inputEscape, modifierFlags: [],
                                               action: #selector(UIViewController.closeOnEscape)))
            }
        }
    }
}

extension UIViewController {
    /// Closes the sheet this screen is part of, unless it has asked to stay open (unsaved changes, say).
    @objc func closeOnEscape() {
        var top = view.window?.rootViewController?.presentedViewController
        while let next = top?.presentedViewController { top = next }
        guard let top, !top.isModalInPresentation, !top.isBeingDismissed else { return }
        top.dismiss(animated: true)
    }
}

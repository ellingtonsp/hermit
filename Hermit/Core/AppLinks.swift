import SwiftUI
import UIKit

/// Opens Google links in Google's apps. `https` links to Gmail never reach the Gmail app by themselves,
/// so each one tries the app that claims the link, then Google's URL scheme, then the browser.
/// Opening a scheme simply fails when the app isn't installed, so no list of schemes is needed.
enum AppLinks {
    /// What a tapped link does anywhere in the app. A bot writes these links, so only everyday kinds leave
    /// the app, and anything else is dropped. "vnc" is one of them: it opens a screen viewer, which asks
    /// before it connects anywhere. A file's name opens in the app's own viewer.
    /// Links the app builds itself (Calendar, Reminders, Settings, the computer button) don't come through
    /// here. They call `UIApplication.shared.open`, or `TidingsOpen.open`, directly.
    @MainActor static let action = OpenURLAction { url in
        if let path = FileLinks.path(from: url) {
            // No screen said whose file this is, so only a full path can be found.
            FilePresenter.show(path, bot: nil)
            return .handled
        }
        // Schemes are compared in lower case, since "HTTPS://" is the same link.
        let scheme = url.scheme?.lowercased() ?? ""
        guard scheme == "https" else {
            return ["http", "mailto", "tel", "sms", "vnc"].contains(scheme) ? .systemAction : .discarded
        }
        Task { @MainActor in await AppLinks.open(url) }
        return .handled
    }

    @MainActor static func open(_ url: URL) async {
        let application = UIApplication.shared
        if await application.open(url, options: [.universalLinksOnly: true]) { return }
        if let app = appURL(for: url), await application.open(app) { return }
        await application.open(url)
    }

    /// The address that opens this link in a Google app, or nil for anything else.
    static func appURL(for url: URL) -> URL? {
        guard url.scheme == "https", let host = url.host() else { return nil }
        let path = url.path()
        switch host {
        case "mail.google.com":
            return gmailURL(for: url)
        case "calendar.google.com":
            return URL(string: "googlecalendar://")
        case "drive.google.com":
            return swapScheme(of: url, to: "googledrive")
        case "docs.google.com":
            if path.hasPrefix("/spreadsheets") { return swapScheme(of: url, to: "googlesheets") }
            if path.hasPrefix("/presentation") { return swapScheme(of: url, to: "googleslides") }
            if path.hasPrefix("/document") { return swapScheme(of: url, to: "googledocs") }
            return swapScheme(of: url, to: "googledrive")
        default:
            return nil
        }
    }

    private static func swapScheme(of url: URL, to scheme: String) -> URL? {
        var parts = URLComponents(url: url, resolvingAgainstBaseURL: false)
        parts?.scheme = scheme
        return parts?.url
    }

    /// Gmail's app has no link that opens one message: every form tried on a phone ended in its own
    /// "Unable to understand the link" error. So a Gmail link opens the app, which is what the owner chose
    /// over the web page in Safari.
    private static func gmailURL(for url: URL) -> URL? {
        URL(string: "googlegmail://")
    }
}

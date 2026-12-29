import Observation
import SwiftUI
import UIKit

/// Real site icons for linked apps, fetched from the site itself and cached.
/// Until one arrives, or if a site has none, a lettered tile stands in.
@MainActor
@Observable
final class AppIconCache {
    static let shared = AppIconCache()

    private var icons: [String: UIImage] = [:]
    @ObservationIgnored private var requested = Set<String>()
    @ObservationIgnored private var tiles: [String: UIImage] = [:]

    /// App names a card may use, mapped to the site that owns the icon.
    private static let domains: [String: String] = [
        "notion": "www.notion.so", "gmail": "mail.google.com", "google calendar": "calendar.google.com",
        "google drive": "drive.google.com", "google docs": "docs.google.com", "slack": "slack.com",
        "linear": "linear.app", "github": "github.com", "figma": "www.figma.com", "linkedin": "www.linkedin.com",
        "vercel": "vercel.com", "canva": "www.canva.com", "stripe": "stripe.com", "asana": "asana.com",
        "hubspot": "www.hubspot.com", "salesforce": "www.salesforce.com", "pipedrive": "www.pipedrive.com",
        "attio": "attio.com", "jira": "www.atlassian.com", "clickup": "clickup.com", "monday": "monday.com",
        "airtable": "airtable.com",
    ]

    /// SF Symbols for system-style apps, which look better than a favicon.
    static func symbol(for app: String?) -> String? {
        switch app?.lowercased() {
        case "mail", "email": "envelope"
        case "calendar": "calendar"
        case "messages": "message"
        case "phone": "phone"
        case "reminders": "checklist"
        case "notes": "note.text"
        case "files": "folder"
        case nil: "sparkles"
        default: nil
        }
    }

    static func host(forApp app: String?, url: String?) -> String? {
        if let url, let host = URL(string: url)?.host() { return host }
        return app.flatMap { domains[$0.lowercased()] }
    }

    /// Kinds of document that have a mark of their own, which their site doesn't serve as its icon.
    private static let marks: [String: String] = [
        "docs.google.com/document": "https://ssl.gstatic.com/docs/doclist/images/mediatype/icon_1_document_x32.png",
        "docs.google.com/spreadsheets": "https://ssl.gstatic.com/docs/doclist/images/mediatype/icon_1_spreadsheet_x32.png",
        "docs.google.com/presentation": "https://ssl.gstatic.com/docs/doclist/images/mediatype/icon_1_presentation_x32.png",
        "docs.google.com/forms": "https://ssl.gstatic.com/docs/doclist/images/mediatype/icon_2_form_x32.png",
    ]

    /// Mail, Calendar and Docs links all show the Google mark, unless the kind of document has its own.
    private func iconHost(_ host: String) -> String {
        if Self.marks[host] != nil { return host }
        return host == "google.com" || host.hasSuffix(".google.com") ? "www.google.com" : host
    }

    func image(for host: String) -> UIImage? { icons[iconHost(host)] }

    func load(_ linkHost: String) {
        let host = iconHost(linkHost)
        guard requested.insert(host).inserted else { return }
        // Saved from an earlier launch, so it's there at once and needs no download.
        if let saved = try? Data(contentsOf: Self.file(for: host)), let image = UIImage(data: saved) {
            arrived(image, host: host)
            return
        }
        Task {
            var candidates = ["https://\(host)/apple-touch-icon.png"]
            if let mark = Self.marks[host] {
                candidates = [mark]
            } else {
                if let declared = await Self.declaredIcon(host: host) { candidates.insert(declared, at: 0) }
                candidates.append("https://\(host)/favicon.ico")
            }
            for candidate in candidates {
                guard let url = URL(string: candidate),
                      let (data, response) = try? await URLSession.shared.data(from: url),
                      (response as? HTTPURLResponse)?.statusCode == 200,
                      let image = UIImage(data: data) else { continue }
                arrived(image, host: host)
                try? data.write(to: Self.file(for: host))
                return
            }
        }
    }

    static let iconArrived = Notification.Name("hermit.iconArrived")

    private func arrived(_ image: UIImage, host: String) {
        icons[host] = image
        tiles[host] = nil
        NotificationCenter.default.post(name: Self.iconArrived, object: nil)
    }

    private static func file(for host: String) -> URL {
        // Beside the bot faces, so a Live Activity can show a connector's icon too.
        ActivityIcon.iconFile(host: host) ?? URL.cachesDirectory.appending(path: "icon-\(host.replacingOccurrences(of: "/", with: "_"))")
    }

    /// Many apps keep their icon at a custom path, named only in the home page's head.
    private static func declaredIcon(host: String) async -> String? {
        guard let root = URL(string: "https://\(host)/"),
              let (data, _) = try? await URLSession.shared.data(from: root),
              let html = String(data: data.prefix(200_000), encoding: .utf8) else { return nil }
        let tags = html.matches(of: /<link[^>]+>/).map { String($0.0) }
        let tag = tags.first { $0.contains("apple-touch-icon") } ?? tags.first { $0.contains("rel=\"icon\"") }
        guard let tag, let href = tag.firstMatch(of: /href="([^"]+)"/)?.1 else { return nil }
        return URL(string: String(href), relativeTo: root)?.absoluteString
    }

    /// A 22pt rounded tile sized to sit in a line of body text.
    func inlineTile(for host: String) -> UIImage {
        if let known = tiles[iconHost(host)], image(for: host) != nil { return known }
        let tile = drawTile(for: host)
        if image(for: host) != nil { tiles[iconHost(host)] = tile }
        return tile
    }

    private func drawTile(for host: String) -> UIImage {
        let size = CGSize(width: 22, height: 22)
        let rect = CGRect(origin: .zero, size: size)
        return UIGraphicsImageRenderer(size: size).image { _ in
            UIBezierPath(roundedRect: rect, cornerRadius: 6).addClip()
            if let icon = image(for: host) {
                UIColor.white.setFill()
                UIRectFill(rect)
                icon.draw(in: rect.insetBy(dx: 2, dy: 2))
            } else {
                UIColor(white: 0.3, alpha: 1).setFill()
                UIRectFill(rect)
                let name = host.replacingOccurrences(of: "www.", with: "")
                let letter = String(name.prefix(1)).uppercased() as NSString
                let attributes: [NSAttributedString.Key: Any] = [
                    .font: UIFont.systemFont(ofSize: 13, weight: .semibold), .foregroundColor: UIColor.white,
                ]
                let box = letter.size(withAttributes: attributes)
                letter.draw(at: CGPoint(x: (22 - box.width) / 2, y: (22 - box.height) / 2), withAttributes: attributes)
            }
        }
    }
}

/// The icon tile at the top of a card.
struct AppTile: View {
    let app: String?
    let url: String?
    var size: CGFloat = 32
    @State private var icons = AppIconCache.shared

    private var host: String? { AppIconCache.host(forApp: app, url: url) }

    var body: some View {
        Group {
            if let host, let image = icons.image(for: host) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .padding(size * 0.1)
                    .background(Color.white)
            } else if let symbol = AppIconCache.symbol(for: app) {
                Image(systemName: symbol)
                    .font(.system(size: scaled(size * 0.5), weight: .medium))
                    .foregroundStyle(Theme.primary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Theme.fill)
            } else {
                Text(String((app ?? "?").prefix(1)).uppercased())
                    .font(.system(size: scaled(size * 0.5), weight: .semibold))
                    .foregroundStyle(Theme.primary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Theme.fill)
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.26, style: .continuous))
        .task(id: host) { if let host { icons.load(host) } }
        .accessibilityHidden(true)
    }
}

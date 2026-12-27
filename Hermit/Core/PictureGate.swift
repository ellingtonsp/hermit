import Foundation

/// Which web pictures wait for a tap. A picture loads by asking its site for its address, so whatever is
/// written into the address reaches that site just by the reply being shown. Text in an email or on a page can
/// talk a bot into writing such an address, so one that looks like it carries something is held until you ask
/// for it. It's a sign, not proof: something short or disguised can still pass.
enum PictureGate {
    static let key = "pictures.allowedSites"
    /// Posted on the main thread, with the site as `object`, when a tap lets its pictures load.
    static let allowed = Notification.Name("hermit.pictureSiteAllowed")

    static func holds(_ url: URL, defaults: UserDefaults = .standard) -> Bool {
        guard carriesData(url) else { return false }
        return !(defaults.stringArray(forKey: key) ?? []).contains(site(url))
    }

    /// Remembered by its full host, so allowing one site allows no neighbour of it.
    static func allow(_ url: URL, defaults: UserDefaults = .standard) {
        let host = site(url)
        var sites = defaults.stringArray(forKey: key) ?? []
        guard !host.isEmpty, !sites.contains(host) else { return }
        sites.append(host)
        defaults.set(sites, forKey: key)
        NotificationCenter.default.post(name: allowed, object: host)
    }

    static func site(_ url: URL) -> String { url.host()?.lowercased() ?? "" }

    /// Sizes, formats and ids are short. Sentences, addresses and encoded text aren't.
    static func carriesData(_ url: URL) -> Bool {
        guard let parts = URLComponents(url: url, resolvingAgainstBaseURL: true) else { return true }
        if parts.user != nil || parts.password != nil { return true }
        if (parts.host ?? "").split(separator: ".").contains(where: { $0.count >= 40 }) { return true }
        if (parts.percentEncodedQuery ?? "").count > 200 { return true }
        for item in parts.queryItems ?? [] {
            for text in [item.name, item.value ?? ""] where text.count >= 40 || words(text) >= 3 || text.contains("@") { return true }
        }
        // A file's own name can be a few words, so a path gets more room.
        return parts.path.split(separator: "/").contains { $0.count >= 120 || words(String($0)) >= 8 }
    }

    private static func words(_ text: String) -> Int {
        text.split(whereSeparator: { $0.isWhitespace || $0 == "+" }).count
    }
}

import Foundation

/// The site each connector lives at, so a step that calls one can show its icon. The Mac reads them from
/// each bot's config; the bridge has the same rule (`site_host`), and both must give the same site.
enum ConnectorSites {
    private static let prefixes: Set<String> = ["mcp", "api", "www", "app"]

    /// mcp.notion.com is notion.com. Nothing for an address that isn't a site, such as one on the Mac itself.
    static func site(ofURL url: String?) -> String? {
        guard let host = url.flatMap({ URL(string: $0) })?.host()?.lowercased() else { return nil }
        var labels = host.split(separator: ".").map(String.init)
        while labels.count > 2, let first = labels.first, prefixes.contains(first) { labels.removeFirst() }
        let site = labels.joined(separator: ".")
        guard labels.count > 1, site.wholeMatch(of: /[a-z0-9.-]+/) != nil, site.wholeMatch(of: /[0-9.]+/) == nil else { return nil }
        return site
    }

    /// A connector's name as it appears inside a tool's name: wispr-flow is wispr_flow.
    static func key(_ name: String) -> String {
        String(name.lowercased().map { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_") ? $0 : "_" })
    }
}

extension HermesAPI {
    /// Every bot this device can open, with its connectors' sites.
    func connectorSites() async throws -> [String: [String: String]] {
        struct Answer: Decodable { let sites: [String: [String: String]] }
        return try JSONDecoder().decode(Answer.self, from: await send(bridgeRequest("/connectors/sites"))).sites
    }
}

extension AppStore {
    /// Asked at most every ten minutes. The icons are fetched now, so a Live Activity that starts while the
    /// app is closed already has them.
    func loadConnectorSites() async {
        if let asked = connectorSitesAsked, Date.now.timeIntervalSince(asked) < 600 { return }
        guard let api = pairedProfiles.first.flatMap({ api(for: $0) }) else { return }
        connectorSitesAsked = .now
        guard let sites = try? await api.connectorSites() else { return }
        if sites != connectorSites {
            connectorSites = sites
            UserDefaults.standard.set(sites, forKey: "connectorSites")
        }
        for site in Set(sites.values.flatMap(\.values)) { AppIconCache.shared.load(site) }
    }

    func site(forTool tool: String?, profile: String) -> String? {
        ActivityIcon.connector(forTool: tool).flatMap { connectorSites[profile]?[$0] }
    }
}

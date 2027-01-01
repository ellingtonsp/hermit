import Foundation

/// An MCP server a bot can use, such as Notion or Linear, managed through Hermes' gateway.
struct Connector: Decodable, Identifiable, Hashable, Sendable {
    let name: String
    let url: String?
    let transport: String?
    let auth: String?
    let enabled: Bool
    let signedIn: Bool?
    let status: String
    let tools: Int
    let needsAuth: Bool
    let plugin: String?

    var id: String { name }

    enum CodingKeys: String, CodingKey {
        case name, url, transport, auth, enabled, status, tools, plugin
        case signedIn = "signed_in"
        case needsAuth = "needs_auth"
    }

    /// What the row says about it, in plain words.
    var summary: String {
        if !enabled { return "Off" }
        if needsAuth || (auth == "oauth" && signedIn == false) { return "Needs sign-in" }
        switch status {
        case "connected": return tools == 1 ? "Connected · 1 tool" : "Connected · \(tools) tools"
        case "failed": return "Couldn't connect"
        case "connecting": return "Connecting"
        default: return "Ready"
        }
    }

    var needsSignIn: Bool { auth == "oauth" && (needsAuth || signedIn == false) }

    /// `notion` reads as "Notion", `wispr-flow` as "Wispr Flow".
    var title: String {
        name.split(whereSeparator: { $0 == "-" || $0 == "_" }).map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined(separator: " ")
    }
}

struct ConnectorList: Decodable, Sendable { let connectors: [Connector] }

/// A connector Hermes knows how to set up, ready to add with one tap.
struct CatalogConnector: Decodable, Identifiable, Hashable, Sendable {
    let name: String
    let description: String
    let installed: Bool
    let url: String?
    let requires: [String]

    var id: String { name }
    var title: String { Connector.titleCase(name) }

    /// Those a search finds, by name or what they do. An empty search finds all.
    static func matching(_ search: String, in all: [CatalogConnector]) -> [CatalogConnector] {
        let words = search.trimmingCharacters(in: .whitespaces)
        guard !words.isEmpty else { return all }
        return all.filter { $0.name.localizedCaseInsensitiveContains(words) || $0.title.localizedCaseInsensitiveContains(words)
            || $0.description.localizedCaseInsensitiveContains(words) }
    }
}

struct ConnectorCatalog: Decodable, Sendable { let catalog: [CatalogConnector] }

struct ConnectorSignIn: Decodable, Sendable {
    let session: String
    let authURL: String
    /// The loopback address the provider returns to. The sign-in view stops there and hands it over.
    let redirect: String
    enum CodingKeys: String, CodingKey { case session, redirect; case authURL = "auth_url" }
}

struct ConnectorPoll: Decodable, Sendable {
    let status: String
    let errorMessage: String?
    enum CodingKeys: String, CodingKey { case status; case errorMessage = "error_message" }
}

struct ConnectorTest: Decodable, Sendable {
    let ok: Bool
    let error: String?
    let oauthNeeded: Bool?
    enum CodingKeys: String, CodingKey { case ok, error; case oauthNeeded = "oauth_needed" }
}

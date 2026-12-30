import Foundation

/// The bot browser's live view, from the Mac's bridge: its tabs, one tab's latest picture, and input sent back.
/// A spike: see docs/BOT-BROWSER.md.
struct BrowserTab: Decodable, Identifiable, Equatable, Sendable {
    let id: String
    let title: String
    let url: String
    /// The tab that opened this one, for a pop-up or a link that opens a new tab.
    var opener: String?
    /// The bot whose browser session is on this tab, as that session last said.
    var bot: String?
    /// Some bot's session holds this tab, whichever bot it is.
    var held: Bool?
}

struct BrowserFrame: Sendable {
    let seq: Int
    let jpeg: Data
    /// The page's size in CSS pixels, which input is placed in.
    let size: CGSize
}

extension HermesAPI {
    private struct TabList: Decodable { let tabs: [BrowserTab] }

    func browserTabs() async throws -> [BrowserTab] {
        try JSONDecoder().decode(TabList.self, from: await send(bridgeRequest("/browser/tabs"))).tabs
    }

    /// The tabs, and the bots that browse here (nil from a bridge too old to say).
    struct BrowserState: Decodable, Sendable {
        let tabs: [BrowserTab]
        var bots: [String]?
    }

    func browserState() async throws -> BrowserState {
        try JSONDecoder().decode(BrowserState.self, from: await send(bridgeRequest("/browser/tabs")))
    }

    func browserOpen(_ url: String) async throws -> BrowserTab {
        try JSONDecoder().decode(BrowserTab.self, from: await browserPost("/browser/open", ["url": url]))
    }

    /// Waits up to five seconds for a picture newer than `after`. Nil when the page hasn't changed.
    func browserFrame(tab: String, after: Int) async throws -> BrowserFrame? {
        let query = "tab=\(tab.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "")&after=\(after)"
        var request = try bridgeRequest("/browser/frame?" + query)
        request.timeoutInterval = 15
        let (data, response) = try await ServerTransport.session.data(for: request)
        guard let http = response as? HTTPURLResponse else { return nil }
        if http.statusCode == 204 { return nil }
        guard http.statusCode == 200 else {
            let message = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["error"] as? String
            throw APIError(status: http.statusCode, message: message ?? "The bot browser didn't answer")
        }
        let seq = Int(http.value(forHTTPHeaderField: "X-Frame-Seq") ?? "") ?? after
        let parts = (http.value(forHTTPHeaderField: "X-Frame-Size") ?? "").split(separator: "x").compactMap { Double($0) }
        return BrowserFrame(seq: seq, jpeg: data, size: parts.count == 2 ? CGSize(width: parts[0], height: parts[1]) : .zero)
    }

    /// Types a card's entry into a tab on the card's site, and nowhere else.
    func browserFill(_ entry: RichCard.BrowserEntry, text: String, decision: String? = nil, profile: String? = nil, session: String? = nil) async throws {
        var fields: [String: any Sendable] = ["site": entry.site, "text": text, "enter": entry.enter == true,
                                              "secret": entry.secret == true]
        if let decision { fields["decision"] = decision }
        if let profile { fields["profile"] = profile }
        if let session { fields["session"] = session }
        if let field = entry.field { fields["field"] = field }
        // Which field it's for, by its label, when the card doesn't name the field itself.
        if let label = entry.label { fields["label"] = label }
        if let tab = entry.tab { fields["tab"] = tab }
        _ = try await browserPost("/browser/fill", fields)
    }

    /// What's selected on the page, for the phone's clipboard. Never a password field's text.
    func browserCopy(tab: String) async throws -> String {
        struct Copied: Decodable { let text: String? }
        let data = try await browserPost("/browser/input", ["tab": tab, "kind": "copy"])
        return (try? JSONDecoder().decode(Copied.self, from: data))?.text ?? ""
    }

    /// A login from the phone's password manager: the username, then the password and Enter, into the tab,
    /// and only while it's on `site`.
    /// One request, so the Mac can wait out a two-step sign-in (Google's): the username and Enter, then the
    /// password when its page shows it.
    func browserSignIn(site: String, tab: String, username: String, password: String) async throws {
        _ = try await browserPost("/browser/signin", ["site": site, "tab": tab, "username": username, "password": password])
    }

    /// Pastes into the field focused on the page, and says which. Throws when nothing there takes typing.
    func browserPaste(tab: String, text: String) async throws -> String {
        struct Pasted: Decodable { let into: String? }
        let data = try await browserPost("/browser/input", ["tab": tab, "kind": "text", "text": text, "paste": true])
        return (try? JSONDecoder().decode(Pasted.self, from: data))?.into ?? "the page"
    }

    func browserInput(tab: String, _ fields: [String: any Sendable]) async throws {
        var body = fields
        body["tab"] = tab
        _ = try await browserPost("/browser/input", body)
    }

    func browserPost(_ path: String, _ fields: [String: any Sendable]) async throws -> Data {
        var request = try bridgeRequest(path)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: fields)
        return try await send(request)
    }
}

/// What the computer says about showing its own screen: the switch, and macOS's two permissions for it.
struct ScreenState: Decodable, Sendable, Equatable {
    var on: Bool
    /// False on a computer that can't show its screen, such as a Linux server.
    var supported: Bool
    /// Screen Recording, for the pictures.
    var capture: Bool
    /// Accessibility, for the pointer and the keys.
    var control: Bool
    /// Screen Recording was allowed after the bridge started, which only a bridge started since then can use.
    /// One kept running by the system restarts by itself. Nil from a bridge too old to say.
    var restart: Bool?

    var ready: Bool { capture && control }
}

/// The computer's own screen, pictured the way a tab of the bot browser is. See docs/MAC-SCREEN.md.
extension HermesAPI {
    func screenState() async throws -> ScreenState {
        try JSONDecoder().decode(ScreenState.self, from: await send(bridgeRequest("/screen")))
    }

    /// Has macOS ask, on the computer's own screen, for whichever permission is missing.
    func screenAsk() async throws -> ScreenState {
        try JSONDecoder().decode(ScreenState.self, from: await browserPost("/screen/ask", [:]))
    }

    /// Waits up to five seconds for a picture newer than `after`, no longer than `size` pixels on a side.
    func screenFrame(after: Int, size: Int) async throws -> BrowserFrame? {
        try await livePicture("/screen/frame?after=\(after)&size=\(size)", after: after)
    }

    /// The next picture of a screen that's being watched, or nil when nothing on it moved.
    func livePicture(_ path: String, after: Int) async throws -> BrowserFrame? {
        var request = try bridgeRequest(path)
        request.timeoutInterval = 15
        let (data, response) = try await ServerTransport.session.data(for: request)
        guard let http = response as? HTTPURLResponse else { return nil }
        if http.statusCode == 204 { return nil }
        guard http.statusCode == 200 else {
            let message = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["error"] as? String
            throw APIError(status: http.statusCode, message: message ?? "The screen didn't answer")
        }
        let seq = Int(http.value(forHTTPHeaderField: "X-Frame-Seq") ?? "") ?? after
        let parts = (http.value(forHTTPHeaderField: "X-Frame-Size") ?? "").split(separator: "x").compactMap { Double($0) }
        return BrowserFrame(seq: seq, jpeg: data, size: parts.count == 2 ? CGSize(width: parts[0], height: parts[1]) : .zero)
    }

    func screenInput(_ fields: [String: any Sendable]) async throws {
        _ = try await browserPost("/screen/input", fields)
    }
}


/// A login saved in the password manager Hermes uses, by name. Its password never comes to this device.
struct SavedLogin: Decodable, Identifiable, Equatable, Sendable {
    let id: String
    let label: String
    var username: String?
    /// Which manager holds it, such as "1Password".
    var source: String?

    /// The username, and the manager when it's known: "ada@example.com · 1Password".
    var detail: String {
        [username, source].compactMap { $0?.isEmpty == false ? $0 : nil }.joined(separator: " · ")
    }
}

/// The saved logins that fit one page, or why there are none.
struct SavedLogins: Decodable, Equatable, Sendable {
    let site: String
    let logins: [SavedLogin]
    var note: String?
}

/// What one bot can reach in the password manager, for the owner's check in Settings.
struct VaultBot: Decodable, Identifiable, Equatable, Sendable {
    let profile: String
    var sources: [String] = []
    var locked: [String] = []
    var vaults: [String] = []
    var logins = 0
    var failed: Bool?
    var id: String { profile }

    /// One line on what this bot has: "12 logins in Bots", "1Password isn't open to this bot", "No password manager".
    var summary: String {
        if failed == true { return "Couldn't be read" }
        if sources.isEmpty { return locked.first.map { "\($0) isn't open to this bot" } ?? "No password manager" }
        let count = logins == 1 ? "1 login" : "\(logins) logins"
        return vaults.isEmpty ? "\(count) in \(sources.joined(separator: " and "))" : "\(count) in \(vaults.joined(separator: ", "))"
    }
}

extension HermesAPI {
    private static func escaped(_ text: String) -> String {
        text.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""
    }

    /// The logins saved for the page a tab is on, or for a card's site when it names no tab.
    func savedLogins(tab: String?, site: String, profile: String?) async throws -> SavedLogins {
        var query = tab.map { "tab=\(Self.escaped($0))" } ?? "site=\(Self.escaped(site))"
        if let profile { query += "&profile=\(Self.escaped(profile))" }
        var request = try bridgeRequest("/browser/logins?" + query)
        request.timeoutInterval = 60
        return try JSONDecoder().decode(SavedLogins.self, from: await send(request))
    }

    /// Has the computer fill a saved login, or its one-time code, into the page. Nothing secret passes through here.
    func fillSavedLogin(_ login: SavedLogin, site: String, tab: String?, profile: String?, code: Bool = false,
                        decision: String? = nil, session: String? = nil) async throws {
        var fields: [String: any Sendable] = ["site": site, "id": login.id, "code": code]
        if let tab { fields["tab"] = tab }
        if let profile { fields["profile"] = profile }
        if let decision { fields["decision"] = decision }
        if let session { fields["session"] = session }
        _ = try await browserPost("/browser/login", fields)
    }

    func vaultStatus() async throws -> [VaultBot] {
        struct Status: Decodable { let bots: [VaultBot] }
        var request = try bridgeRequest("/browser/vault")
        request.timeoutInterval = 90
        return try JSONDecoder().decode(Status.self, from: await send(request)).bots
    }
}

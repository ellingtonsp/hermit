import Foundation
import WebKit

/// For a server behind a reverse proxy with its own sign-in, such as Authelia, Authentik, oauth2-proxy or
/// Pomerium in front of OIDC. Hermit's key alone gets bounced to the proxy's login page, so the app signs in
/// there once, in a web view, and sends the proxy's session cookie with every request after that. Proxies
/// that take a service token instead, such as Cloudflare Access, get extra headers from Settings.
@MainActor @Observable
final class ProxyAuth {
    static let shared = ProxyAuth()

    /// The server whose login page came back in place of an answer, waiting for the person to sign in.
    var pending: URL?
    /// A screen is showing the sign-in itself, so the app-wide sheet stays away. Two sign-ins at once share one
    /// cookie jar, and the second overwrites the first one's anti-forgery state, so the proxy refuses it.
    var shownHere = false
    private var lastProbe: Date?
    /// The host Hermit signed in through, while it holds that session.
    private(set) var signedInHost: String?

    nonisolated private static let cookieAccount = "proxy.cookies"
    nonisolated private static let headerAccount = "proxy.headers"
    private static let hostKey = "proxy.host"

    private init() {
        restore()
        // Proxies renew their session as they go. Each renewal is saved, so a relaunch brings back the newest
        // cookie rather than the one from the sign-in, which may have run out by then.
        NotificationCenter.default.addObserver(forName: .NSHTTPCookieManagerCookiesChanged, object: nil, queue: .main) { _ in
            Task { @MainActor in ProxyAuth.shared.keepRenewed() }
        }
    }

    private var savePending = false

    /// Saves the cookies for the host Hermit signed in through, a moment after they change.
    private func keepRenewed() {
        guard let host = signedInHost, !savePending else { return }
        savePending = true
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(2))
            savePending = false
            let cookies = (HTTPCookieStorage.shared.cookies ?? []).filter { cookie in
                let domain = cookie.domain.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))
                return host == domain || host.hasSuffix("." + domain)
            }
            if !cookies.isEmpty { save(cookies) }
        }
    }

    // MARK: Requests

    /// Extra headers from Settings, one "Name: value" per line, read where requests are made on any thread.
    nonisolated static var extraHeaders: [(String, String)] {
        guard let text = Keychain.read(account: headerAccount) else { return [] }
        return text.split(whereSeparator: \.isNewline).compactMap { line in
            guard let colon = line.firstIndex(of: ":") else { return nil }
            let name = line[..<colon].trimmingCharacters(in: .whitespaces)
            let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            return name.isEmpty || value.isEmpty ? nil : (name, value)
        }
    }

    /// Every request to the server carries the extra headers and says it wants JSON, so a proxy that answers
    /// with a page is easy to tell apart.
    nonisolated static func decorate(_ request: inout URLRequest) {
        if request.value(forHTTPHeaderField: "Accept") == nil {
            request.setValue("application/json", forHTTPHeaderField: "Accept")
        }
        for (name, value) in extraHeaders { request.setValue(value, forHTTPHeaderField: name) }
    }

    /// True when what came back is a sign-in page, not the server: the request ended up on another host, or
    /// on a proxy's own sign-in path, or got a web page where JSON was asked for.
    nonisolated static func isLoginPage(_ response: URLResponse, for request: URLRequest) -> Bool {
        guard let http = response as? HTTPURLResponse, let asked = request.url, let landed = http.url else { return false }
        if landed.host()?.lowercased() != asked.host()?.lowercased() { return true }
        let path = landed.path.lowercased()
        if ["/oauth2/", "/outpost.goauthentik.io/", "/.pomerium/", "/cdn-cgi/access/", "/api/oidc/"].contains(where: path.contains) {
            return true
        }
        let type = http.value(forHTTPHeaderField: "Content-Type")?.lowercased() ?? ""
        let wantedJSON = request.value(forHTTPHeaderField: "Accept")?.contains("json") == true
        return type.hasPrefix("text/html") && (wantedJSON || [401, 403].contains(http.statusCode))
    }

    /// Asks for a sign-in to this server, unless one is already showing.
    nonisolated static func needsSignIn(for url: URL) {
        guard let root = root(of: url) else { return }
        Task { @MainActor in
            // The proxy asked again, so the session Settings would call "Signed in" has run out.
            shared.signedInHost = nil
            if shared.pending == nil { shared.pending = root }
        }
    }

    /// oauth2-proxy answers a request that asks for JSON with a bare 401 rather than its sign-in page, which
    /// looks just like a key the server refused. So after a 401 or 403, the server's root is asked the way a
    /// browser would: a proxy sends that to its sign-in, while Hermes's own server answers 404.
    nonisolated static func checkRefusal(_ response: URLResponse, for request: URLRequest) {
        guard let http = response as? HTTPURLResponse, [401, 403].contains(http.statusCode),
              let url = request.url, let root = root(of: url) else { return }
        Task { @MainActor in
            guard shared.pending == nil, shared.lastProbe.map({ Date.now.timeIntervalSince($0) > 20 }) ?? true else { return }
            shared.lastProbe = .now
            if await shared.signInStandsInWay(root) {
                shared.signedInHost = nil
                shared.pending = root
            }
        }
    }

    /// Whether the server's root, asked for as a page, ends up at a sign-in instead.
    func signInStandsInWay(_ server: URL) async -> Bool {
        await signInAnswer(server) ?? false
    }

    /// The same, or nil when the address couldn't be reached at all.
    func signInAnswer(_ server: URL) async -> Bool? {
        var request = URLRequest(url: server)
        request.timeoutInterval = 15
        request.setValue("text/html", forHTTPHeaderField: "Accept")
        Self.decorate(&request)
        guard let (_, response) = try? await ServerTransport.session.data(for: request) else { return nil }
        if let http = response as? HTTPURLResponse,
           ServerRedirectGuard.blockedDestination(http, for: request) != nil { return true }
        return Self.isLoginPage(response, for: request)
    }

    nonisolated static func root(of url: URL) -> URL? {
        guard let scheme = url.scheme, let host = url.host() else { return nil }
        let port = url.port.map { ":\($0)" } ?? ""
        return URL(string: "\(scheme)://\(host)\(port)/")
    }

    nonisolated static let signInMessage = "Your server's sign-in page answered instead. Sign in there to continue."

    // MARK: Session

    /// After a sign-in in the web view: its cookies go where every request reads them, and into the Keychain
    /// so they outlive the app. Then the server is asked again, to be sure the proxy lets Hermit through.
    func adopt(from store: WKHTTPCookieStore, server: URL) async -> Bool {
        let cookies = await store.allCookies()
        for cookie in cookies { HTTPCookieStorage.shared.setCookie(cookie) }
        guard await reachesServer(server) else { return false }
        save(cookies)
        signedInHost = server.host()
        UserDefaults.standard.set(server.host(), forKey: Self.hostKey)
        pending = nil
        return true
    }

    /// Whether a request now gets past the proxy. Asked as a page, since some proxies give API calls a bare
    /// 401 whether or not you're signed in to them.
    func reachesServer(_ server: URL) async -> Bool {
        await !signInStandsInWay(server)
    }

    func signOut() async {
        let keep = Set(HTTPCookieStorage.shared.cookies ?? [])
        for cookie in keep { HTTPCookieStorage.shared.deleteCookie(cookie) }
        let types = WKWebsiteDataStore.allWebsiteDataTypes()
        await WKWebsiteDataStore.default().removeData(ofTypes: types, modifiedSince: .distantPast)
        Keychain.delete(account: Self.cookieAccount)
        signedInHost = nil
    }

    var hasHeaders: Bool { !Self.extraHeaders.isEmpty }

    var headerText: String { Keychain.read(account: Self.headerAccount) ?? "" }

    func setHeaders(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { Keychain.delete(account: Self.headerAccount) } else { _ = Keychain.save(trimmed, account: Self.headerAccount) }
    }

    private struct SavedCookie: Codable {
        let name, value, domain, path: String
        let secure: Bool
        let expires: Double?
    }

    private func save(_ cookies: [HTTPCookie]) {
        let saved = cookies.map { SavedCookie(name: $0.name, value: $0.value, domain: $0.domain, path: $0.path,
                                              secure: $0.isSecure, expires: $0.expiresDate?.timeIntervalSince1970) }
        if let data = try? JSONEncoder().encode(saved), let text = String(data: data, encoding: .utf8) {
            _ = Keychain.save(text, account: Self.cookieAccount)
        }
    }

    /// Puts back the session from the last sign-in. Cookies that have expired stay out, and the proxy asks
    /// again when it wants.
    private func restore() {
        guard let text = Keychain.read(account: Self.cookieAccount),
              let saved = try? JSONDecoder().decode([SavedCookie].self, from: Data(text.utf8)) else { return }
        var hosts: [String] = []
        for cookie in saved {
            if let expires = cookie.expires, expires < Date.now.timeIntervalSince1970 { continue }
            var properties: [HTTPCookiePropertyKey: Any] = [.name: cookie.name, .value: cookie.value,
                                                            .domain: cookie.domain, .path: cookie.path]
            if cookie.secure { properties[.secure] = "TRUE" }
            if let expires = cookie.expires { properties[.expires] = Date(timeIntervalSince1970: expires) }
            if let made = HTTPCookie(properties: properties) {
                HTTPCookieStorage.shared.setCookie(made)
                hosts.append(cookie.domain.trimmingCharacters(in: CharacterSet(charactersIn: ".")))
            }
        }
        // The server's own host, not whichever cookie came first, which can be the sign-in provider's.
        let server = UserDefaults.standard.string(forKey: Self.hostKey)
        signedInHost = hosts.isEmpty ? nil : (server ?? hosts.first)
    }
}

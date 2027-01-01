import Foundation
import Observation

/// Signs in to a Hermes dashboard and asks the bot there to install Hermit's plugin, then pairs with what it
/// reports. The password is only used for this sign-in, and nothing from the session is saved.
@MainActor
@Observable
final class DashboardSetup {
    struct Approval: Equatable {
        let command: String
        let requestID: String?
    }

    struct PairingResult: Equatable {
        let address: String
        let code: String
    }

    private(set) var pendingPairing: PairingResult?
    private(set) var completed = false
    private(set) var status: String?
    private(set) var approval: Approval?
    private(set) var isWorking = false
    var errorText: String?

    @ObservationIgnored private var urlSession = URLSession(configuration: .ephemeral, delegate: DashboardRedirectGuard(), delegateQueue: nil)
    @ObservationIgnored private var socket: URLSessionWebSocketTask?
    @ObservationIgnored private var sessionID: String?
    @ObservationIgnored private var seen = ""
    @ObservationIgnored private var nextID = 2

    static func result(in text: String) -> (address: String, code: String)? {
        guard let address = text.firstMatch(of: /Address:\s*(https?:\/\/[^\s\\"]+)/),
              let code = text.firstMatch(of: /Code:\s*([2-9A-Z]{4}-[2-9A-Z]{4})/) else { return nil }
        return (String(address.1), String(code.1))
    }

    static func validatedAddress(_ address: String, approvedHTTPOrigin: String?) throws -> URL {
        var root = address.trimmingCharacters(in: .whitespacesAndNewlines)
        if !root.contains("://") { root = "https://" + root }
        while root.hasSuffix("/") { root.removeLast() }
        return try ServerAddress.validate(root, approvedHTTPOrigin: approvedHTTPOrigin)
    }

    static func webSocketURL(_ base: URL, ticket: String) throws -> URL {
        var parts = URLComponents(url: base.appending(path: "api/ws"), resolvingAgainstBaseURL: false)
        parts?.scheme = base.scheme?.lowercased() == "http" ? "ws" : "wss"
        parts?.queryItems = [URLQueryItem(name: "ticket", value: ticket)]
        guard let url = parts?.url else { throw ServerAddress.Problem.invalid }
        return url
    }

    /// Whether the address a bot reported is the dashboard's own computer: the same host, or a name in the same
    /// tailnet. Any other Tailscale name could be a stranger's, since anyone can make one public.
    static func isSameServer(_ address: String, as dashboard: String) -> Bool {
        func host(_ text: String) -> String? {
            URL(string: text.contains("://") ? text : "https://" + text)?.host()?.lowercased()
        }
        func tailnet(_ host: String) -> String? {
            let parts = host.split(separator: ".", omittingEmptySubsequences: false)
            return host.hasSuffix(".ts.net") && parts.count == 4 ? parts.suffix(3).joined(separator: ".") : nil
        }
        guard let found = host(address), let own = host(dashboard.trimmingCharacters(in: .whitespacesAndNewlines)) else { return false }
        return found == own || (tailnet(found) != nil && tailnet(found) == tailnet(own))
    }

    /// Validate the returned server before offering consent; approval never permits public HTTP. The address comes
    /// from a bot's words, so one that isn't the dashboard's own computer waits for the owner too.
    static func needsPairingApproval(_ address: String, dashboard: String, approvedHTTPOrigin: String?) throws -> Bool {
        guard let url = URL(string: address) else { throw ServerAddress.Problem.invalid }
        _ = try ServerAddress.validate(address, approvedHTTPOrigin: ServerAddress.origin(url))
        return !isSameServer(address, as: dashboard)
            || (url.scheme?.lowercased() == "http" && ServerAddress.origin(url) != approvedHTTPOrigin)
    }

    func start(address: String, username: String, password: String, store: AppStore,
               approvedHTTPOrigin: String? = nil) async {
        guard !isWorking else { return }
        isWorking = true
        completed = false
        pendingPairing = nil
        errorText = nil
        defer { isWorking = false }
        do {
            let found = try await prepare(address: address, username: username, password: password,
                                          approvedHTTPOrigin: approvedHTTPOrigin)
            if try Self.needsPairingApproval(found.address, dashboard: address, approvedHTTPOrigin: approvedHTTPOrigin) {
                pendingPairing = found
                status = nil
                return
            }
            status = "Connecting"
            try await store.claim(address: found.address, code: found.code, approvedHTTPOrigin: approvedHTTPOrigin)
            completed = true
        } catch { show(error) }
    }

    func connectPending(store: AppStore, approvedHTTPOrigin: String?) async {
        guard !isWorking, let found = pendingPairing else { return }
        isWorking = true
        errorText = nil
        status = "Connecting"
        defer { isWorking = false }
        do {
            try await store.claim(address: found.address, code: found.code, approvedHTTPOrigin: approvedHTTPOrigin)
            pendingPairing = nil
            completed = true
        } catch { show(error) }
    }

    /// The dashboard session ends before pairing. No password or dashboard cookies persist across attempts.
    func prepare(address: String, username: String, password: String,
                 approvedHTTPOrigin: String?) async throws -> PairingResult {
        approval = nil
        sessionID = nil
        seen = ""
        nextID = 2
        let base = try Self.validatedAddress(address, approvedHTTPOrigin: approvedHTTPOrigin)
        urlSession.invalidateAndCancel()
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 15
        configuration.timeoutIntervalForResource = 600
        urlSession = URLSession(configuration: configuration, delegate: DashboardRedirectGuard(), delegateQueue: nil)
        defer {
            socket?.cancel(with: .goingAway, reason: nil)
            socket = nil
            approval = nil
            urlSession.invalidateAndCancel()
        }
        status = "Signing in"
        try await signIn(base, username: username, password: password)
        status = "Starting your bot"
        let ticket = try await webSocketTicket(base)
        try await open(base: base, ticket: ticket)
        let timeout = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(600)) } catch { return }
            self?.socket?.cancel(with: .goingAway, reason: nil)
        }
        defer { timeout.cancel() }
        status = "Your bot is installing Hermit"
        let found = try await waitForResult()
        return PairingResult(address: found.address, code: found.code)
    }

    private func show(_ error: Error) {
        if let problem = error as? ServerAddress.Problem {
            errorText = problem.localizedDescription
        } else if let api = error as? APIError {
            errorText = api.message
        } else if status == "Starting your bot" || status == "Your bot is installing Hermit" {
            errorText = "The dashboard chat connection closed or couldn't open. Check that the dashboard works in your browser and that any reverse proxy supports WebSockets. You can also use Copy Setup Prompt in Hermit."
        } else {
            errorText = PairingHelp.message(for: error)
        }
        status = nil
    }

    nonisolated static func listsJobs(_ payload: [String: Any]?) -> Bool {
        guard let jobs = payload?["jobs"], !(jobs is NSNull) else { return false }
        return (jobs as? [Any])?.isEmpty != true
    }

    func answer(allow: Bool) {
        guard let approval, let sessionID else { return }
        self.approval = nil
        var params: [String: Any] = ["session_id": sessionID, "choice": allow ? "once" : "deny"]
        params["request_id"] = approval.requestID
        Task { try? await send("approval.respond", params) }
    }

    private func signIn(_ base: URL, username: String, password: String) async throws {
        var request = URLRequest(url: base.appending(path: "auth/password-login"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: ["provider": "basic", "username": username, "password": password])
        let (_, response) = try await urlSession.data(for: request)
        try checkRedirect(response)
        switch (response as? HTTPURLResponse)?.statusCode {
        case 200: return
        case 401: throw APIError(status: 401, message: "That username or password didn't work.")
        case 429: throw APIError(status: 429, message: "Too many tries. Wait a moment and try again.")
        case 404: throw APIError(status: 404, message: "This dashboard doesn't use a password. Use the setup prompt instead.")
        default: throw APIError(status: 0, message: "Couldn't sign in to that dashboard.")
        }
    }

    private func webSocketTicket(_ base: URL) async throws -> String {
        var request = URLRequest(url: base.appending(path: "api/auth/ws-ticket"))
        request.httpMethod = "POST"
        let (data, response) = try await urlSession.data(for: request)
        try checkRedirect(response)
        guard (response as? HTTPURLResponse)?.statusCode == 200,
              let ticket = (try JSONSerialization.jsonObject(with: data) as? [String: Any])?["ticket"] as? String else {
            throw APIError(status: 0, message: "The dashboard signed you in, but wouldn't open a chat.")
        }
        return ticket
    }

    private func checkRedirect(_ response: URLResponse) throws {
        if let http = response as? HTTPURLResponse, (300..<400).contains(http.statusCode) {
            throw APIError(status: 0, message: "The dashboard redirected this sign-in. Enter its final address; Hermit won't forward your password or sign-in ticket to a redirected address.")
        }
    }

    private func open(base: URL, ticket: String) async throws {
        let url = try Self.webSocketURL(base, ticket: ticket)
        let task = urlSession.webSocketTask(with: url)
        task.maximumMessageSize = 16 * 1024 * 1024
        task.resume()
        socket = task
        try await send("session.create", ["cols": 80], id: 1)
    }

    private func send(_ method: String, _ params: [String: Any], id: Int? = nil) async throws {
        let requestID = id ?? nextID
        if id == nil { nextID += 1 }
        let body: [String: Any] = ["jsonrpc": "2.0", "id": requestID, "method": method, "params": params]
        let data = try JSONSerialization.data(withJSONObject: body)
        try await socket?.send(.string(String(decoding: data, as: UTF8.self)))
    }

    private func waitForResult() async throws -> (address: String, code: String) {
        let deadline = Date.now.addingTimeInterval(600)
        while Date.now < deadline, let socket {
            let raw: Data
            switch try await socket.receive() {
            case .data(let data): raw = data
            case .string(let text): raw = Data(text.utf8)
            @unknown default: continue
            }
            // Reads every event, since the result may only reach a tool's output before the restart ends the turn.
            seen += String(decoding: raw, as: UTF8.self)
            if let found = Self.result(in: seen) { return found }
            guard let message = try JSONSerialization.jsonObject(with: raw) as? [String: Any] else { continue }
            if message["id"] as? Int == 1, let result = message["result"] as? [String: Any], let session = result["session_id"] as? String {
                sessionID = session
                try await send("prompt.submit", ["session_id": session, "text": SetupPrompt.text])
            } else if message["id"] as? Int == 1, message["error"] != nil {
                throw APIError(status: 0, message: "Your bot couldn't start here. Use the setup prompt instead.")
            }
            guard let params = message["params"] as? [String: Any], let type = params["type"] as? String else { continue }
            let payload = params["payload"] as? [String: Any]
            if type == "approval.request", Self.listsJobs(payload) {
                // Several jobs to schedule, which this screen can't show. Setup needs none of them, and an Allow here
                // would save them all.
                var params: [String: Any] = ["choice": "deny"]
                params["session_id"] = sessionID
                params["request_id"] = payload?["request_id"]
                try await send("approval.respond", params)
            } else if type == "approval.request" {
                approval = Approval(command: payload?["command"] as? String ?? payload?["description"] as? String ?? "A setup step",
                                    requestID: payload?["request_id"] as? String)
            } else if type == "clarify.request" {
                throw APIError(status: 0, message: "Your bot has a question. Open your dashboard's chat to finish, or use the setup prompt.")
            }
        }
        throw APIError(status: 0, message: "Your bot didn't finish. Check your dashboard's chat, or use the setup prompt.")
    }

}

/// Dashboard credentials and one-use tickets must never follow a redirect.
private final class DashboardRedirectGuard: NSObject, URLSessionTaskDelegate, Sendable {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

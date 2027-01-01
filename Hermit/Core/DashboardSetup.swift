import Foundation
import Observation

/// Signs in to a Hermes dashboard and asks the bot there to install Hermit's plugin, then pairs with what it
/// reports. The password is only used for this sign-in, and nothing from the session is saved.
@MainActor
@Observable
final class DashboardSetup {
    /// One step the bot waits on. Hermes has asked in three ways, and the answer goes back the way it came:
    /// - Hermes's gateway: an `approval.request` event with a `prompt_id` and the turn it belongs to.
    /// - The dashboard's own chats, since 0.21.3: a JSON-RPC request named `approval`, answered as one.
    /// - Before that: an `approval.request` event with a `request_id`, or none at all before 0.20.2.
    struct Approval: Hashable {
        enum Source: Hashable {
            case prompt(String, generation: Int?)
            case serverRequest(String)
            case event(String?)
        }
        let command: String
        let reason: String?
        let session: String?
        let source: Source
    }

    struct PairingResult: Equatable {
        let address: String
        let code: String
    }

    private(set) var pendingPairing: PairingResult?
    private(set) var completed = false
    private(set) var status: String?
    private(set) var approvals: [Approval] = []
    /// The answer on its way. Its card stays, without working buttons, until Hermes has it.
    private(set) var answering: Approval?
    private(set) var answerFailed = false
    private(set) var isWorking = false
    var errorText: String?

    @ObservationIgnored private var urlSession = URLSession(configuration: .ephemeral, delegate: DashboardRedirectGuard(), delegateQueue: nil)
    @ObservationIgnored private var socket: URLSessionWebSocketTask?
    @ObservationIgnored private var sessionID: String?
    @ObservationIgnored private var seen = ""
    @ObservationIgnored private var nextID = 2
    @ObservationIgnored private var answerID: Int?
    @ObservationIgnored private var submitID: Int?
    @ObservationIgnored private var throughGateway = false

    /// The one on screen. Any others wait behind it, oldest first.
    var approval: Approval? { approvals.first }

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
        clearApprovals()
        sessionID = nil
        seen = ""
        nextID = 2
        submitID = nil
        throughGateway = false
        let base = try Self.validatedAddress(address, approvedHTTPOrigin: approvedHTTPOrigin)
        urlSession.invalidateAndCancel()
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 15
        configuration.timeoutIntervalForResource = 600
        urlSession = URLSession(configuration: configuration, delegate: DashboardRedirectGuard(), delegateQueue: nil)
        defer {
            socket?.cancel(with: .goingAway, reason: nil)
            socket = nil
            clearApprovals()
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

    /// What this screen can't put fairly, so it's denied. Setup needs none of it.
    /// - Several jobs to schedule, since an Allow here could save them all.
    /// - A folder or a site for a sandbox, since even "once" lasts there.
    /// - An approval the dashboard translated for an older app, since it leaves the jobs out. Hermit only sends what
    ///   current Hermes takes as it is, so the dashboard shouldn't translate for it.
    nonisolated static func mustDeny(_ payload: [String: Any]?, serverRequest: String? = nil) -> Bool {
        listsJobs(payload)
            || ["access", "network"].contains((payload?["approval_kind"] ?? payload?["kind"]) as? String)
            || serverRequest?.hasPrefix("relay-prompt-") == true
    }

    private func clearApprovals() {
        approvals = []
        answering = nil
        answerID = nil
        answerFailed = false
    }

    private func remove(_ source: Approval.Source) {
        if approval?.source == source { answerFailed = false }
        approvals.removeAll { $0.source == source }
        if answering?.source == source { answering = nil; answerID = nil }
    }

    /// Answers the approval that was on screen when it was tapped, for this once.
    func answer(_ approval: Approval, allow: Bool) {
        guard approval == self.approval, answering == nil else { return }
        answering = approval
        answerFailed = false
        Task {
            do {
                try await reply(to: approval, allow: allow)
                // A response frame gets no reply of its own. The others stay until Hermes says it has the answer.
                if case .serverRequest = approval.source { remove(approval.source) }
            } catch {
                guard answering == approval else { return }
                answering = nil
                answerID = nil
                answerFailed = true
            }
        }
    }

    private func reply(to approval: Approval, allow: Bool) async throws {
        let choice = allow ? "once" : "deny"
        var params: [String: Any] = ["choice": choice]
        params["session_id"] = approval.session ?? sessionID
        switch approval.source {
        case .serverRequest(let id):
            return try await sendFrame(["jsonrpc": "2.0", "id": id, "result": ["choice": choice]])
        case .prompt(let id, let generation):
            params["prompt_id"] = id
            params["execution_generation"] = generation
        case .event(let id):
            params["request_id"] = id
        }
        let id = nextID
        nextID += 1
        if answering == approval { answerID = id }
        try await send("approval.respond", params, id: id)
    }

    private func receive(_ source: Approval.Source, _ payload: [String: Any]?, session: String?) async throws {
        func text(_ key: String) -> String? {
            (payload?[key] as? String).flatMap { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : $0 }
        }
        let command = text("command"), description = text("description")
        let approval = Approval(command: command ?? description ?? "A setup step",
                                reason: command == description || command == nil ? nil : description,
                                session: session, source: source)
        var serverRequest: String?
        if case .serverRequest(let id) = source { serverRequest = id }
        if Self.mustDeny(payload, serverRequest: serverRequest) {
            try await reply(to: approval, allow: false)
        } else if source == .event(nil), approvals.contains(where: { $0.source == source }) {
            // Hermes before 0.20.2 gives no ID and applies an answer to whichever it holds first, which may not be the
            // one on screen. Both are denied, and the bot can ask again.
            remove(source)
            var params: [String: Any] = ["choice": "deny", "all": true]
            params["session_id"] = session ?? sessionID
            try await send("approval.respond", params)
        } else if let index = approvals.firstIndex(where: { $0.source == source }) {
            if answering?.source != source { approvals[index] = approval }
        } else {
            approvals.append(approval)
        }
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
        // Without this, Hermes from 0.21.5 withdraws an approval at once. Older ones refuse it, which changes nothing.
        try await send("client.capabilities", ["server_requests": true])
        try await send("session.create", [:], id: 1)
    }

    private func send(_ method: String, _ params: [String: Any], id: Int? = nil) async throws {
        let requestID = id ?? nextID
        if id == nil { nextID += 1 }
        let body: [String: Any] = ["jsonrpc": "2.0", "id": requestID, "method": method, "params": params]
        try await sendFrame(body)
    }

    private func sendFrame(_ body: [String: Any]) async throws {
        guard let socket else { throw URLError(.networkConnectionLost) }
        let data = try JSONSerialization.data(withJSONObject: body)
        try await socket.send(.string(String(decoding: data, as: UTF8.self)))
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
            if let method = message["method"] as? String, method != "event" {
                try await serverRequest(method, message)
                continue
            }
            if let id = message["id"] as? Int {
                if id == 1, let session = (message["result"] as? [String: Any])?["session_id"] as? String {
                    sessionID = session
                    var params: [String: Any] = ["session_id": session, "text": SetupPrompt.text]
                    // The gateway wants an ID for what's sent, and the dashboard takes an app that leaves it out for an
                    // old one. The dashboard's own chats refuse a field they don't know.
                    if throughGateway { params["submission_id"] = UUID().uuidString }
                    submitID = nextID
                    try await send("prompt.submit", params)
                } else if id == 1 || id == submitID, message["error"] != nil {
                    throw APIError(status: 0, message: "Your bot couldn't start here. Use the setup prompt instead.")
                } else if id == answerID, let answered = answering {
                    if message["error"] == nil {
                        remove(answered.source)
                    } else {
                        answering = nil
                        answerID = nil
                        answerFailed = true
                    }
                }
            }
            guard let params = message["params"] as? [String: Any], let type = params["type"] as? String else { continue }
            let payload = params["payload"] as? [String: Any]
            switch type {
            case "gateway.ready":
                throughGateway = payload?["session_authority"] as? Bool == true
            case "approval.request":
                let source: Approval.Source = if let prompt = payload?["prompt_id"] as? String {
                    .prompt(prompt, generation: (payload?["execution_generation"] ?? params["execution_generation"]) as? Int)
                } else {
                    .event(payload?["request_id"] as? String)
                }
                try await receive(source, payload, session: params["session_id"] as? String)
            case "approval.settled":
                for case .prompt(let id, let generation) in approvals.map(\.source) where id == payload?["prompt_id"] as? String {
                    remove(.prompt(id, generation: generation))
                }
            case "request.cancel":
                if let id = payload?["id"] as? String { remove(.serverRequest(id)) }
            case "message.complete":
                // Hermes before 0.21.3 doesn't say when an approval ends, but none outlasts the turn.
                for case .event(let id) in approvals.map(\.source) { remove(.event(id)) }
            case "clarify.request":
                throw Self.question
            default: break
            }
        }
        throw APIError(status: 0, message: "Your bot didn't finish. Check your dashboard's chat, or use the setup prompt.")
    }

    private static let question = APIError(status: 0, message: "Your bot has a question. Open your dashboard's chat to finish, or use the setup prompt.")

    /// Hermes asks the app something and waits for a frame with the same ID.
    private func serverRequest(_ method: String, _ message: [String: Any]) async throws {
        guard let id = message["id"], !(id is NSNull) else { return }
        let params = message["params"] as? [String: Any]
        let session = params?["session_id"] as? String
        // Another chat's request is for whoever has that chat open, and one refusal can end it for them.
        if let session, !session.isEmpty, session != sessionID { return }
        switch method {
        case "approval":
            if let id = id as? String { return try await receive(.serverRequest(id), params, session: session) }
        case "clarify":
            throw Self.question
        default: break
        }
        // A password, a secret or a window to read: setup has none of them, and without an answer the bot waits.
        try await sendFrame(["jsonrpc": "2.0", "id": id,
                             "error": ["code": -32601, "message": "Hermit can't do this during setup."]])
    }
}

/// Dashboard credentials and one-use tickets must never follow a redirect.
private final class DashboardRedirectGuard: NSObject, URLSessionTaskDelegate, Sendable {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

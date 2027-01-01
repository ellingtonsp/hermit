import Foundation
import Observation

/// Signs in to a Hermes dashboard and asks the bot there to install Hermit's plugin, then pairs with what it
/// reports. The password is only used for this sign-in, and nothing from the session is saved.
@MainActor
@Observable
final class DashboardSetup {
    /// One command the bot waits on. The answer goes back the way Hermes asked.
    struct Approval: Hashable {
        enum Source: Hashable {
            /// Hermes's gateway: an `approval.request` event, with a `prompt_id` and the turn it belongs to.
            case prompt(String, generation: Int?)
            /// The dashboard's own chats: a JSON-RPC request named `approval`, answered as one.
            case serverRequest(String)
        }
        let command: String
        let reason: String?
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
    @ObservationIgnored private var nextID = 2
    @ObservationIgnored private var answerID: Int?
    @ObservationIgnored private var submitID: Int?
    @ObservationIgnored private var throughGateway = false
    @ObservationIgnored private var canDecline = false
    @ObservationIgnored private var deniedUnseen = false

    /// The one on screen. Any others wait behind it, oldest first.
    var approval: Approval? { approvals.first }

    /// The address and the code after it, from one piece of output.
    static func result(in output: Any?) -> PairingResult? {
        guard let output else { return nil }
        let text = output as? String ?? (try? JSONSerialization.data(withJSONObject: output, options: [.fragmentsAllowed, .withoutEscapingSlashes]))
            .map { String(decoding: $0, as: UTF8.self) } ?? ""
        let pair = /Address:\s*(https?:\/\/[^\s\\"]+)(?:(?!Address:)[\s\S])*?Code:\s*([2-9A-Z]{4}-[2-9A-Z]{4})/
        return text.firstMatch(of: pair).map { PairingResult(address: String($0.1), code: String($0.2)) }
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

    func start(address: String, username: String, password: consuming String, store: AppStore,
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
            try await claim(found, store: store, approvedHTTPOrigin: approvedHTTPOrigin)
        } catch { show(error) }
    }

    func connectPending(store: AppStore, approvedHTTPOrigin: String?) async {
        guard !isWorking, let found = pendingPairing else { return }
        isWorking = true
        errorText = nil
        defer { isWorking = false }
        do {
            try await claim(found, store: store, approvedHTTPOrigin: approvedHTTPOrigin)
            pendingPairing = nil
        } catch { show(error) }
    }

    /// Closing the screen cancels setup, but not a claim on its way: the code works once, and stopping could lose the keys.
    private func claim(_ found: PairingResult, store: AppStore, approvedHTTPOrigin: String?) async throws {
        try Task.checkCancellation()
        status = "Connecting"
        try await Task {
            try await store.claim(address: found.address, code: found.code, approvedHTTPOrigin: approvedHTTPOrigin)
        }.value
        completed = true
    }

    /// The dashboard session ends before pairing. No password or dashboard cookies persist across attempts.
    func prepare(address: String, username: String, password: consuming String,
                 approvedHTTPOrigin: String?) async throws -> PairingResult {
        clearApprovals()
        sessionID = nil
        nextID = 2
        submitID = nil
        throughGateway = false
        canDecline = false
        deniedUnseen = false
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
        let task = urlSession.webSocketTask(with: try Self.webSocketURL(base, ticket: ticket))
        task.maximumMessageSize = 16 * 1024 * 1024
        task.resume()
        socket = task
        let timeout = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(600)) } catch { return }
            self?.socket?.cancel(with: .goingAway, reason: nil)
        }
        defer { timeout.cancel() }
        status = "Your bot is installing Hermit"
        // Cancelling doesn't end a wait on a socket by itself.
        return try await withTaskCancellationHandler { try await waitForResult() } onCancel: { task.cancel(with: .goingAway, reason: nil) }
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

    /// Only an ordinary command on the dashboard's own computer, which this screen can show in full. Setup needs nothing else,
    /// so a list of jobs, a file edit, a message to send, control of the screen or a folder to open is denied, and so is a kind
    /// Hermit doesn't know.
    nonisolated static func canOffer(_ payload: [String: Any]?) -> Bool {
        guard let payload, let command = payload["command"] as? String,
              !command.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !["execute_code <<", "browser_exec <<"].contains(where: command.hasPrefix),
              ["jobs", "effect", "file_diff", "edit"].allSatisfy({ payload[$0] == nil || payload[$0] is NSNull }),
              ["kind", "approval_kind"].compactMap({ payload[$0] as? String }).allSatisfy(["command", "approval"].contains)
        else { return false }
        // Hermes from 1.1 names the machine for commands and for nothing else.
        if let place = payload["runs_on"] as? String { return place == "local" }
        // The dashboard's own chats before that say which rule asked. Only the rules for commands are written as words, or come
        // from its security scan. Its gateway before that says neither, so nothing is offered.
        guard let rules = payload["pattern_keys"] as? [String], !rules.isEmpty else { return false }
        return rules.allSatisfy { $0.hasPrefix("tirith:") || ($0.contains(" ") && !$0.hasPrefix("plugin_rule:")) }
    }

    /// Spells out characters that can't be seen or that reorder the ones around them, so a command reads as it runs.
    nonisolated static func visible(_ text: String) -> String {
        text.unicodeScalars.map { scalar in
            let hidden = switch scalar.properties.generalCategory {
            case .control: scalar != "\n" && scalar != "\t"
            case .format, .lineSeparator, .paragraphSeparator, .privateUse, .unassigned: true
            case .spaceSeparator: scalar != " "
            default: scalar.properties.isDefaultIgnorableCodePoint
            }
            return hidden ? "\\u{\(String(scalar.value, radix: 16, uppercase: true))}" : String(scalar)
        }.joined()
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
        switch approval.source {
        case .serverRequest(let id):
            try await sendFrame(["jsonrpc": "2.0", "id": id, "result": ["choice": choice]])
        case .prompt(let prompt, let generation):
            var params: [String: Any] = ["prompt_id": prompt, "choice": choice]
            params["session_id"] = sessionID
            params["execution_generation"] = generation
            let id = nextID
            nextID += 1
            if answering == approval { answerID = id }
            try await send("approval.respond", params, id: id)
        }
    }

    private func receive(_ source: Approval.Source, _ payload: [String: Any]?) async throws {
        let command = payload?["command"] as? String ?? "", reason = payload?["description"] as? String ?? ""
        let approval = Approval(command: Self.visible(command), reason: reason.isEmpty || reason == command ? nil : Self.visible(reason),
                                source: source)
        if !Self.canOffer(payload) {
            deniedUnseen = true
            try await reply(to: approval, allow: false)
        } else if let index = approvals.firstIndex(where: { $0.source == source }) {
            if answering?.source != source { approvals[index] = approval }
        } else {
            approvals.append(approval)
        }
    }

    private func signIn(_ base: URL, username: String, password: consuming String) async throws {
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

    private func waitForResult() async throws -> PairingResult {
        // Without this, Hermes withdraws an approval at once.
        try await send("client.capabilities", ["server_requests": true], id: 0)
        try await send("session.create", [:], id: 1)
        let deadline = Date.now.addingTimeInterval(600)
        while Date.now < deadline, let socket {
            let raw: Data
            switch try await socket.receive() {
            case .data(let data): raw = data
            case .string(let text): raw = Data(text.utf8)
            @unknown default: continue
            }
            guard let message = try JSONSerialization.jsonObject(with: raw) as? [String: Any] else { continue }
            if let method = message["method"] as? String, method != "event" {
                try await serverRequest(method, message)
                continue
            }
            if let id = message["id"] as? Int {
                if id == 0 {
                    canDecline = (message["result"] as? [String: Any])?["declines_not_shown"] as? Bool == true
                } else if id == 1, let session = (message["result"] as? [String: Any])?["session_id"] as? String {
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
            if type == "gateway.ready" { throughGateway = payload?["session_authority"] as? Bool == true }
            guard let sessionID, params["session_id"] as? String == sessionID else { continue }
            switch type {
            case "tool.complete":
                // The result may only reach a tool's output before the restart ends the turn. What the tool was asked to do is
                // also here, and isn't read.
                if let found = Self.result(in: payload?["result"]) { return found }
            case "message.interim", "message.complete":
                if let found = Self.result(in: payload?["text"]) { return found }
                if deniedUnseen, type == "message.complete" {
                    throw APIError(status: 0, message: "Your bot asked for something Hermit can't show here, so it was denied. Use the setup prompt, or update Hermes on that computer and try again.")
                }
            case "approval.request":
                guard let prompt = payload?["prompt_id"] as? String else {
                    // Hermes before 0.21.3, which Hermit's plugin can't use either.
                    if let id = payload?["request_id"] as? String {
                        try await send("approval.respond", ["session_id": sessionID, "request_id": id, "choice": "deny"])
                    }
                    throw APIError(status: 0, message: "Hermes on that computer is too old for Hermit. Update Hermes there first, then try again.")
                }
                try await receive(.prompt(prompt, generation: (payload?["execution_generation"] ?? params["execution_generation"]) as? Int), payload)
            case "approval.settled":
                for case .prompt(let id, let generation) in approvals.map(\.source) where id == payload?["prompt_id"] as? String {
                    remove(.prompt(id, generation: generation))
                }
            case "request.cancel":
                if let id = payload?["id"] as? String { remove(.serverRequest(id)) }
            case "clarify.request":
                throw Self.handOff("Your bot has a question.")
            case "connection.request", "secret.request", "sudo.request":
                throw Self.handOff("Your bot needs something Hermit can't show here.")
            case "session.replay_gap":
                // Hermes stopped sending this chat, though the socket stays open.
                throw Self.handOff("Hermit lost touch with your bot.")
            default: break
            }
        }
        throw APIError(status: 0, message: "Your bot didn't finish. Check your dashboard's chat, or use the setup prompt.")
    }

    private static func handOff(_ why: String) -> APIError {
        APIError(status: 0, message: why + " Open your dashboard's chat to finish, or use the setup prompt.")
    }

    /// Hermes asks the app something and waits for a frame with the same ID.
    private func serverRequest(_ method: String, _ message: [String: Any]) async throws {
        let params = message["params"] as? [String: Any]
        // Another chat's request is for whoever has that chat open.
        guard let id = message["id"] as? String, let sessionID, params?["session_id"] as? String == sessionID else { return }
        switch method {
        case "approval": try await receive(.serverRequest(id), params)
        case "clarify": throw Self.handOff("Your bot has a question.")
        case "secret", "sudo": throw Self.handOff("Your bot needs something Hermit can't show here.")
        default:
            // A window to read, say. This code means "not here", and leaves the request to another app that has the chat open.
            // Hermes that doesn't know the code would end the request for everyone, so it gets no answer.
            guard canDecline else { return }
            try await sendFrame(["jsonrpc": "2.0", "id": id, "error": ["code": 4404, "message": "Hermit can't do this during setup."]])
        }
    }
}

/// Dashboard credentials and one-use tickets must never follow a redirect.
private final class DashboardRedirectGuard: NSObject, URLSessionTaskDelegate, Sendable {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

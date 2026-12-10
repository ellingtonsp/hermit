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

    private(set) var status: String?
    private(set) var approval: Approval?
    private(set) var isWorking = false
    var errorText: String?

    @ObservationIgnored private let urlSession = URLSession(configuration: .ephemeral)
    @ObservationIgnored private var socket: URLSessionWebSocketTask?
    @ObservationIgnored private var sessionID: String?
    @ObservationIgnored private var seen = ""
    @ObservationIgnored private var nextID = 2

    static func result(in text: String) -> (address: String, code: String)? {
        guard let address = text.firstMatch(of: /Address:\s*(https:\/\/[^\s\\"]+)/),
              let code = text.firstMatch(of: /Code:\s*([2-9A-Z]{4}-[2-9A-Z]{4})/) else { return nil }
        return (String(address.1), String(code.1))
    }

    func start(address: String, username: String, password: String, store: AppStore) async {
        var root = address.trimmingCharacters(in: .whitespacesAndNewlines)
        while root.hasSuffix("/") { root.removeLast() }
        guard let base = URL(string: root), base.scheme == "https" else {
            errorText = "Use your dashboard's https:// address."
            return
        }
        isWorking = true
        errorText = nil
        defer {
            isWorking = false
            socket?.cancel(with: .goingAway, reason: nil)
            socket = nil
        }
        do {
            status = "Signing in"
            try await signIn(base, username: username, password: password)
            status = "Starting your bot"
            let ticket = try await webSocketTicket(base)
            try await open(root: root, ticket: ticket)
            status = "Your bot is installing Hermit"
            let found = try await waitForResult()
            status = "Connecting"
            try await claim(found, store: store)
        } catch {
            status = nil
            errorText = (error as? APIError)?.message ?? PairingHelp.message(for: error)
        }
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
        guard (response as? HTTPURLResponse)?.statusCode == 200,
              let ticket = (try JSONSerialization.jsonObject(with: data) as? [String: Any])?["ticket"] as? String else {
            throw APIError(status: 0, message: "The dashboard signed you in, but wouldn't open a chat.")
        }
        return ticket
    }

    private func open(root: String, ticket: String) async throws {
        var parts = URLComponents(string: root + "/api/ws")
        parts?.scheme = "wss"
        parts?.queryItems = [URLQueryItem(name: "ticket", value: ticket)]
        guard let url = parts?.url else { throw APIError(status: 0, message: "That address didn't work.") }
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
        try await socket?.send(.data(JSONSerialization.data(withJSONObject: body)))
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
            if type == "approval.request" {
                approval = Approval(command: payload?["command"] as? String ?? payload?["description"] as? String ?? "A setup step",
                                    requestID: payload?["request_id"] as? String)
            } else if type == "clarify.request" {
                throw APIError(status: 0, message: "Your bot has a question. Open your dashboard's chat to finish, or use the setup prompt.")
            }
        }
        throw APIError(status: 0, message: "Your bot didn't finish. Check your dashboard's chat, or use the setup prompt.")
    }

    private func claim(_ found: (address: String, code: String), store: AppStore) async throws {
        try await store.claim(address: found.address, code: found.code)
    }
}

import Foundation

/// A saved connection. It lives on the Mac, which makes the connection, so the phone never holds a key.
struct TerminalHost: Codable, Identifiable, Hashable, Sendable {
    enum Kind: String, Codable, CaseIterable, Sendable {
        case ssh, mosh, local

        var label: String {
            switch self {
            case .ssh: "SSH"
            case .mosh: "Mosh"
            case .local: Host.name
            }
        }
    }

    /// What the connection attaches to, so the work outlives a dropped connection.
    enum Mux: String, Codable, CaseIterable, Sendable {
        case none = "", tmux, herdr

        var label: String {
            switch self {
            case .none: "None"
            case .tmux: "tmux"
            case .herdr: "herdr"
            }
        }
    }

    var id = ""
    var name = ""
    var kind = Kind.ssh
    var host = ""
    var user = ""
    var port = 22
    var mux = Mux.none
    /// The tmux or herdr session to attach to, or start. Empty is herdr's default session.
    var session = ""

    var address: String {
        guard kind != .local else { return "This \(Host.name)" }
        let target = user.isEmpty ? host : "\(user)@\(host)"
        return port == 22 ? target : "\(target):\(port)"
    }
}

/// How a herdr session's agents stand, counted by state: working, blocked, done, idle.
struct HerdrStatus: Decodable, Equatable, Sendable {
    let agents: Int
    let counts: [String: Int]

    /// "1 working · 1 blocked · 4 done", busiest first, or nil with no agents.
    var line: String? {
        let parts = ["working", "blocked", "done", "idle"].compactMap { state in counts[state].map { "\($0) \(state)" } }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}

/// A session running on the Mac. `end` is how much output it has written, all told.
struct TerminalSessionInfo: Decodable, Sendable {
    let id: String
    let host: TerminalHost
    let created: Double
    let ended: Double?
    let code: Int?
}

enum TerminalEvent: Sendable {
    /// Output starting `at` bytes into the session.
    case output(at: Int, Data)
    case ended(code: Int?)
}

private struct TerminalHostList: Decodable { let hosts: [TerminalHost] }
private struct TerminalSessionList: Decodable { let sessions: [TerminalSessionInfo] }

extension HermesAPI {
    func terminalHosts() async throws -> [TerminalHost] {
        try JSONDecoder().decode(TerminalHostList.self, from: await send(bridgeRequest("/terminal/hosts"))).hosts
    }

    func saveTerminalHost(_ host: TerminalHost) async throws -> TerminalHost {
        try JSONDecoder().decode(TerminalHost.self, from: await terminalPost("/terminal/hosts", JSONEncoder().encode(host)))
    }

    func deleteTerminalHost(id: String) async throws {
        _ = try await terminalPost("/terminal/hosts/delete", ["id": id])
    }

    func herdrStatus(session id: String) async throws -> HerdrStatus {
        try JSONDecoder().decode(HerdrStatus.self, from: await send(bridgeRequest("/terminal/herdr?id=\(id)")))
    }

    func terminalSessions() async throws -> [TerminalSessionInfo] {
        try JSONDecoder().decode(TerminalSessionList.self, from: await send(bridgeRequest("/terminal/sessions"))).sessions
    }

    func openTerminal(host: String, cols: Int, rows: Int) async throws -> TerminalSessionInfo {
        let body = try JSONSerialization.data(withJSONObject: ["host": host, "cols": cols, "rows": rows])
        return try JSONDecoder().decode(TerminalSessionInfo.self, from: await terminalPost("/terminal/open", body))
    }

    func terminalInput(id: String, data: Data) async throws {
        _ = try await terminalPost("/terminal/input", ["id": id, "data": data.base64EncodedString()])
    }

    func terminalResize(id: String, cols: Int, rows: Int) async throws {
        let body = try JSONSerialization.data(withJSONObject: ["id": id, "cols": cols, "rows": rows])
        _ = try await terminalPost("/terminal/resize", body)
    }

    /// A PNG goes on the Mac's clipboard and the session gets Ctrl+V, as pasting there would.
    func pasteTerminalImage(id: String, png: Data) async throws {
        _ = try await terminalPost("/terminal/paste-image", ["id": id, "data": png.base64EncodedString()])
    }

    func closeTerminal(id: String) async throws {
        _ = try await terminalPost("/terminal/close", ["id": id])
    }

    /// Output from `offset` on, as the Mac writes it. Asked again with the last offset, it carries on
    /// exactly where it stopped.
    func terminalStream(id: String, from offset: Int) -> AsyncThrowingStream<TerminalEvent, Error> {
        let source = self
        return AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    var request = try source.bridgeRequest("/terminal/stream?id=\(id)&from=\(offset)")
                    request.timeoutInterval = 60
                    let (bytes, response) = try await ServerTransport.session.bytes(for: request)
                    try HermesAPI.passProxy(response, for: request)
                    let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                    guard status == 200 else { throw APIError(status: status, message: "That session has closed.") }
                    struct Event: Decodable { let at: Int?; let data: String?; let ended: Bool?; let code: Int? }
                    for try await line in bytes.lines where line.hasPrefix("data:") {
                        guard let event = try? JSONDecoder().decode(Event.self, from: Data(line.dropFirst(5).utf8)) else { continue }
                        if event.ended == true {
                            continuation.yield(.ended(code: event.code))
                        } else if let at = event.at, let text = event.data, let data = Data(base64Encoded: text) {
                            continuation.yield(.output(at: at, data))
                        }
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    private func terminalPost(_ path: String, _ fields: [String: String]) async throws -> Data {
        try await terminalPost(path, JSONSerialization.data(withJSONObject: fields))
    }

    private func terminalPost(_ path: String, _ body: Data) async throws -> Data {
        var request = try bridgeRequest(path)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = body
        return try await send(request)
    }
}

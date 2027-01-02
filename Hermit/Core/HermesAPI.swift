import Foundation

struct MailAccount: Decodable, Hashable, Sendable {
    let email: String
    let `default`: Bool
}

private struct LinkRules: Decodable { let rules: [LinkRule] }
private struct MailAccounts: Decodable { let accounts: [MailAccount] }
private struct MailReceipt: Decodable { let id: String }
private struct CalendarAccounts: Decodable { let accounts: [String] }

/// What came of an invitation: the event in Google Calendar, and its Meet link if it has one.
struct InviteReceipt: Codable, Equatable, Sendable {
    let id: String
    var link: String?
    var meet: String?
    var guests: Int?
}

struct APIError: LocalizedError, Sendable {
    let status: Int
    let message: String
    /// The bridge's own name for what's wrong, where the app does something about it.
    var code: String?
    var errorDescription: String? { message }

    /// Another answer to an approval or a question came first, so this one did nothing.
    static let alreadyAnswered = "already_answered"
    var isAlreadyAnswered: Bool { code == Self.alreadyAnswered }
}

/// Talks to one profile. Named profiles live under `/p/<profile>/` with their own key.
struct HermesAPI: Sendable {
    let baseURL: URL
    let profile: String
    let key: String
    /// True when `key` is this device's own. Hermes's API doesn't know such keys, so its requests go to the
    /// bridge, which checks the key and passes them on with the profile's real one.
    var viaBridge = false

    private struct ErrorBody: Decodable {
        struct Detail: Decodable { let message: String?, code: String? }
        let error: Detail?
    }

    private func url(_ path: String) -> URL? {
        if viaBridge { return URL(string: bridgeRoot + "/hermes/\(profile)" + path) }
        let prefix = profile == "default" ? "" : "/p/\(profile)"
        let root = baseURL.absoluteString.hasSuffix("/") ? String(baseURL.absoluteString.dropLast()) : baseURL.absoluteString
        return URL(string: root + prefix + path)
    }

    /// Where a request for this profile's own API is sent, for tests.
    func address(of path: String) -> String? { url(path)?.absoluteString }

    /// Where the bridge is: under /app at the paired address.
    private var bridgeRoot: String {
        let root = baseURL.absoluteString.hasSuffix("/") ? String(baseURL.absoluteString.dropLast()) : baseURL.absoluteString
        #if DEBUG
        // HERMES_BRIDGE=http://127.0.0.1:8660 talks to a bridge run by hand, to try one before it's installed.
        if let other = ProcessInfo.processInfo.environment["HERMES_BRIDGE"] { return other }
        #endif
        return root + "/app"
    }

    private func request(_ path: String, method: String = "GET", json: [String: any Sendable]? = nil,
                         headers: [String: String] = [:]) throws -> URLRequest {
        guard let url = url(path) else { throw APIError(status: 0, message: "Invalid server address") }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.timeoutInterval = 30
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        headers.forEach { request.setValue($1, forHTTPHeaderField: $0) }
        ProxyAuth.decorate(&request)
        if let json {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: json)
        }
        return request
    }

    func send(_ request: URLRequest) async throws -> Data {
        // The demo has no Mac. Its made-up one answers here, so nothing leaves the device.
        if DemoServer.handles(request) { return try DemoServer.answer(request) }
        let data: Data, response: URLResponse
        do {
            (data, response) = try await ServerTransport.session.data(for: request)
        } catch let error as URLError {
            Diagnostics.noteFailure(status: 0, request: request, detail: "network \(error.code.rawValue)")
            throw error
        }
        try Self.passProxy(response, for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            Diagnostics.noteFailure(status: status, request: request)
            // Hermes answers with either `{"error": {"message": ...}}` or `{"error": "..."}`.
            let detail = (try? JSONDecoder().decode(ErrorBody.self, from: data))?.error
            let message = detail?.message ?? (try? JSONDecoder().decode(PlainError.self, from: data))?.error
            throw APIError(status: status, message: message ?? "Request failed (\(status))", code: detail?.code)
        }
        return data
    }

    private struct PlainError: Decodable { let error: String? }

    /// A reverse proxy's sign-in page in place of an answer asks for a sign-in, and fails the request plainly.
    static func passProxy(_ response: URLResponse, for request: URLRequest) throws {
        if let http = response as? HTTPURLResponse, let asked = request.url,
           let destination = ServerRedirectGuard.blockedDestination(http, for: request) {
            if asked.scheme == "https", destination.scheme == "http" {
                throw APIError(status: 0, message: "The server redirected HTTPS to HTTP. Hermit won't downgrade a secure connection.")
            }
            ProxyAuth.needsSignIn(for: asked)
            throw APIError(status: 401, message: ProxyAuth.signInMessage)
        }
        guard ProxyAuth.isLoginPage(response, for: request), let url = request.url else {
            ProxyAuth.checkRefusal(response, for: request)
            return
        }
        ProxyAuth.needsSignIn(for: url)
        throw APIError(status: 401, message: ProxyAuth.signInMessage)
    }

    private func get<T: Decodable>(_ path: String) async throws -> T {
        try JSONDecoder().decode(T.self, from: await send(request(path)))
    }

    func health() async throws { _ = try await send(request("/v1/capabilities")) }

    /// Everything about one subject, from every bot's chats and from Tidings.
    func subject(_ name: String) async throws -> SubjectPage {
        var parts = URLComponents()
        parts.queryItems = [URLQueryItem(name: "name", value: name)]
        return try await cached(bridgeRequest("/subject?" + (parts.percentEncodedQuery ?? "")), key: PageCache.subject(name))
    }
    func capabilities() async throws -> Capabilities { try await get("/v1/capabilities") }

    func latestSession() async throws -> SessionInfo? {
        let list: SessionList = try await get("/api/sessions?source=api_server&limit=1")
        return list.data.first
    }

    /// The Bot Chat if there is one. Only looks, where `botChat` makes one that's missing.
    func existingBotChat() async throws -> SessionInfo? {
        let list: SessionList = try await get("/api/sessions?title=Bot%20Chat&include_hidden=1&limit=200")
        return list.data.first { $0.title == "Bot Chat" }
    }

    /// The profile's permanent conversation, shared with Desktop and every other surface.
    /// It's hidden from normal listings, so it has to be looked up by title.
    func botChat() async throws -> SessionInfo {
        if let chat = try await existingBotChat() { return chat }
        let data = try await send(request("/api/sessions", method: "POST",
                                          json: ["title": "Bot Chat", "source": "bot_peer_dm"]))
        return try JSONDecoder().decode(SessionEnvelope.self, from: data).session
    }

    /// Every conversation on this profile, from any surface.
    func allSessions(limit: Int) async throws -> [SessionInfo] {
        let list: SessionList = try await get("/api/sessions?limit=\(limit)")
        return list.data
    }

    func sessions(limit: Int) async throws -> [SessionInfo] {
        let list: SessionList = try await get("/api/sessions?source=api_server&limit=\(limit)")
        return list.data
    }

    func session(_ id: String) async throws -> SessionInfo {
        let envelope: SessionEnvelope = try await get("/api/sessions/\(id)")
        return envelope.session
    }

    func createSession(title: String) async throws -> SessionInfo {
        let data = try await send(request("/api/sessions", method: "POST", json: ["title": title]))
        return try JSONDecoder().decode(SessionEnvelope.self, from: data).session
    }

    func messages(session: String) async throws -> [TranscriptMessage] {
        let data = try await send(request("/api/sessions/\(session)/messages?inline_images=false"))
        let page = try JSONDecoder().decode(TranscriptPage.self, from: data)
        ChatCache.save(data, session: session)
        return page.data
    }

    /// Older rows: `limit` of them, `offset` back from the newest, oldest first. The Mac sends 500 at most.
    /// Compacted rows are included, since search finds them and Hermes keeps them for display.
    func olderMessages(session: String, offset: Int, limit: Int) async throws -> [TranscriptMessage] {
        let page: TranscriptPage = try await get(
            "/api/sessions/\(session)/messages?inline_images=false&order=latest&limit=\(limit)&offset=\(offset)&include_compacted=true")
        return page.data
    }

    /// The newest rows, cheap enough to poll while a turn runs.
    func recentMessages(session: String, limit: Int = 12) async throws -> [TranscriptMessage] {
        let page: TranscriptPage = try await get("/api/sessions/\(session)/messages?inline_images=false&order=latest&limit=\(limit)")
        return page.data
    }

    /// Ends every message the app sends. It's invisible, and the hermes-cards plugin
    /// uses it to add phone guidance to these turns only.
    static let appMarker = "\u{2063}"

    /// Runs outlive the connection, so a backgrounded phone doesn't cancel the agent's turn.
    /// Hermes starts one run for each `key` and answers the same words under it again with that run, for a day after it ends.
    func startRun(input: String, session: String, key: String = UUID().uuidString) async throws -> String {
        let data = try await send(request("/v1/runs", method: "POST", json: ["input": input + Self.appMarker, "session_id": session],
                                          headers: ["Idempotency-Key": key]))
        return try JSONDecoder().decode(RunCreated.self, from: data).runId
    }

    func run(_ id: String) async throws -> RunStatus { try await get("/v1/runs/\(id)") }

    func stop(run id: String) async throws {
        _ = try await send(request("/v1/runs/\(id)/stop", method: "POST", json: [:]))
    }

    func approve(run id: String, control: PendingControl, choice: String) async throws {
        try Self.checkTaken(await send(request("/v1/runs/\(id)/approval", method: "POST", json: [
            "request_id": control.promptId,
            "execution_generation": control.executionGeneration,
            "choice": choice,
        ])))
    }

    /// Hermes answers an approval or a question someone else already answered with a 200 that says so. The bridge
    /// makes that a refusal since 0.75.68, but an older one and Hermes's own API don't.
    private static func checkTaken(_ data: Data) throws {
        if (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["status"] as? String == "already_resolved" {
            throw APIError(status: 409, message: "That was already answered.", code: APIError.alreadyAnswered)
        }
    }

    func clarify(run id: String, control: PendingControl, answer: String) async throws {
        try Self.checkTaken(await send(request("/v1/runs/\(id)/clarify", method: "POST", json: [
            "request_id": control.promptId,
            "execution_generation": control.executionGeneration,
            "answer": answer,
        ])))
    }

    func events(run id: String) -> AsyncThrowingStream<RunEvent, Error> {
        let source = self
        return AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    var request = try source.request("/v1/runs/\(id)/events")
                    request.timeoutInterval = 600
                    request.setValue("text/event-stream", forHTTPHeaderField: "Accept")
                    // Nothing streams in the demo, so it ends before connecting.
                    if DemoServer.handles(request) { return continuation.finish() }
                    let (bytes, response) = try await ServerTransport.session.bytes(for: request)
                    try HermesAPI.passProxy(response, for: request)
                    let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                    guard status == 200 else { throw APIError(status: status, message: "Stream failed (\(status))") }
                    for try await line in bytes.lines where line.hasPrefix("data:") {
                        let payload = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
                        if let event = try? JSONDecoder().decode(RunEvent.self, from: Data(payload.utf8)) {
                            continuation.yield(event)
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

    // MARK: Mac bridge, served beside the API under /app

    func bridgeRequest(_ path: String) throws -> URLRequest {
        let root = baseURL.absoluteString.hasSuffix("/") ? String(baseURL.absoluteString.dropLast()) : baseURL.absoluteString
        var address = root + "/app"
        #if DEBUG
        // HERMES_BRIDGE=http://127.0.0.1:8660 talks to a bridge run by hand, to try one before it's installed.
        if let other = ProcessInfo.processInfo.environment["HERMES_BRIDGE"] { address = other }
        #endif
        guard let url = URL(string: address + path) else { throw APIError(status: 0, message: "Invalid server address") }
        var request = URLRequest(url: url)
        request.timeoutInterval = 30
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        ProxyAuth.decorate(&request)
        return request
    }

    /// True only when the Mac answers and has no bridge. A bridge that's restarting or out of reach isn't missing.
    func bridgeIsMissing() async -> Bool {
        guard let request = try? bridgeRequest("/health") else { return false }
        do {
            _ = try await send(request)
            return false
        } catch {
            return (error as? APIError)?.status == 404
        }
    }

    /// A document or image from this bot's folder on the Mac, by the path or name the bot wrote.
    func file(_ path: String) async throws -> (data: Data, name: String) {
        var parts = URLComponents()
        parts.queryItems = [URLQueryItem(name: "profile", value: profile), URLQueryItem(name: "path", value: path)]
        var request = try bridgeRequest("/files?" + (parts.percentEncodedQuery ?? ""))
        request.timeoutInterval = 60
        if DemoServer.handles(request) {
            return (try DemoServer.answer(request), path.split(separator: "/").last.map(String.init) ?? "File")
        }
        let (data, response) = try await ServerTransport.session.data(for: request)
        try Self.passProxy(response, for: request)
        let http = response as? HTTPURLResponse
        guard http?.statusCode == 200 else {
            let message = (try? JSONDecoder().decode(ErrorBody.self, from: data))?.error?.message
            throw APIError(status: http?.statusCode ?? 0, message: message ?? "Request failed (\(http?.statusCode ?? 0))")
        }
        let sent = http?.value(forHTTPHeaderField: "X-File-Name")?.removingPercentEncoding
        return (data, sent ?? path.split(separator: "/").last.map(String.init) ?? "File")
    }

    /// Bots made on the Mac since this device was paired, with their keys, and any that still need setup.
    /// Only the default bot's key may ask.
    func newBots(have: [String]) async throws -> NewBots {
        var request = try bridgeRequest("/pair/new")
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: ["have": have])
        return try JSONDecoder().decode(NewBots.self, from: await send(request))
    }

    /// The devices that hold a key of their own, and whether the Mac accepts only those.
    func devices() async throws -> DeviceKeys {
        try JSONDecoder().decode(DeviceKeys.self, from: await send(bridgeRequest("/access/devices")))
    }

    /// Trades the keys this device holds for one of its own.
    func enrollDevice(name: String) async throws -> PairingCode {
        try JSONDecoder().decode(PairingCode.self, from: await accessPost("/access/enroll", ["name": name]))
    }

    func revokeDevice(_ id: String) async throws -> DeviceKeys {
        try JSONDecoder().decode(DeviceKeys.self, from: await accessPost("/access/revoke", ["id": id]))
    }

    /// Allows the terminal on a device, or takes it away. Only a device it's allowed on can do this.
    func allowTerminal(device id: String, _ on: Bool) async throws -> DeviceKeys {
        try JSONDecoder().decode(DeviceKeys.self, from: await accessPost("/access/terminal", ["id": id, "on": on]))
    }

    /// The same for the screen, bot browser, saved logins and Watching.
    func allowComputer(device id: String, _ on: Bool) async throws -> DeviceKeys {
        try JSONDecoder().decode(DeviceKeys.self, from: await accessPost("/access/computer", ["id": id, "on": on]))
    }

    /// The same for sending mail and invites.
    func allowMail(device id: String, _ on: Bool) async throws -> DeviceKeys {
        try JSONDecoder().decode(DeviceKeys.self, from: await accessPost("/access/mail", ["id": id, "on": on]))
    }

    func onlyDeviceKeys(_ on: Bool) async throws -> DeviceKeys {
        try JSONDecoder().decode(DeviceKeys.self, from: await accessPost("/access/settings", ["only": on]))
    }

    private func accessPost(_ path: String, _ fields: [String: any Sendable]) async throws -> Data {
        var request = try bridgeRequest(path)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: fields)
        return try await send(request)
    }

    func bots() async throws -> [BotInfo] {
        try JSONDecoder().decode(BotInfoList.self, from: await send(bridgeRequest("/bots"))).bots
    }

    /// Makes a full Hermes bot: a profile with its own settings, memory and model. Returns the profile's
    /// name. Hermes copies its built-in skills in, which can take longer than most requests.
    func createBot(name: String, job: String) async throws -> String {
        struct Created: Decodable { let profile: String }
        var request = try bridgeRequest("/bots")
        request.httpMethod = "POST"
        request.timeoutInterval = 120
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: ["name": name, "job": job])
        do {
            return try JSONDecoder().decode(Created.self, from: await send(request)).profile
        } catch let error as APIError where error.status == 404 {
            throw APIError(status: 404, message: "Update the Hermit plugin on your \(Host.name) to make bots from here.")
        }
    }

    func avatar(of profile: String) async throws -> Data {
        try await send(bridgeRequest("/avatars/\(profile).png"))
    }

    struct CardDesign: Decodable, Identifiable, Sendable {
        let owner: String
        let name: String
        let description: String
        let off: Bool
        let app: String?
        let preview: RichCard?
        var id: String { owner + "/" + name }
    }

    private struct CardDesignList: Decodable { let kinds: [CardDesign] }

    /// The card designs bots have saved, each bot's own and the shared ones.
    func cardDesigns() async throws -> [CardDesign] {
        try JSONDecoder().decode(CardDesignList.self, from: await send(bridgeRequest("/cards/kinds"))).kinds
    }

    func changeCardDesign(_ design: CardDesign, off: Bool? = nil, remove: Bool = false) async throws -> [CardDesign] {
        var request = try bridgeRequest("/cards/kinds")
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        var fields: [String: Any] = ["owner": design.owner, "name": design.name]
        if let off { fields["off"] = off }
        if remove { fields["remove"] = true }
        request.httpBody = try JSONSerialization.data(withJSONObject: fields)
        return try JSONDecoder().decode(CardDesignList.self, from: await send(request)).kinds
    }

    @discardableResult
    private func bridgePost(_ path: String, body: Data, type: String = "application/json") async throws -> Data {
        var request = try bridgeRequest(path)
        request.httpMethod = "POST"
        request.setValue(type, forHTTPHeaderField: "Content-Type")
        request.httpBody = body
        return try await send(request)
    }

    func inbox(_ sessions: [[String: String]]) async throws -> [InboxState] {
        var request = try bridgeRequest("/inbox/state")
        request.httpMethod = "POST"
        request.httpBody = try JSONSerialization.data(withJSONObject: ["sessions": sessions])
        return try JSONDecoder().decode(InboxStates.self, from: await send(request)).items
    }

    /// Stops a card waiting on you everywhere: Home, Needs You and other devices.
    /// `label` is what was chosen, kept on the Mac so the card shows it in its own chat wherever it was answered.
    /// `why` is your reason for dismissing it, which its bot is told.
    func closeCard(session: String, card: String, dismissed: Bool, label: String? = nil, why: String? = nil) async throws {
        var fields: [String: Any] = ["profile": profile, "session": session, "card": card, "dismissed": dismissed]
        if let label { fields["label"] = label }
        if let why { fields["why"] = why }
        try await bridgePost("/inbox/close", body: JSONSerialization.data(withJSONObject: fields))
    }

    /// Puts a card off until a day (YYYY-MM-DD), on every device, or brings it back now with nil.
    func moveCard(session: String, card: String, day: String?) async throws {
        var fields: [String: Any] = ["profile": profile, "session": session, "card": card]
        if let day { fields["day"] = day }
        try await bridgePost("/inbox/move", body: JSONSerialization.data(withJSONObject: fields))
    }

    struct CardAnswers: Decodable {
        let answers: [String: String]
        /// Nil from an older Mac.
        var history: [String: CardHistory]?
    }

    /// What was chosen on this chat's answered cards, from any device or page, and why cards changed or closed.
    func cardAnswers(session: String) async throws -> CardAnswers {
        var parts = URLComponents()
        parts.queryItems = [URLQueryItem(name: "profile", value: profile), URLQueryItem(name: "session", value: session)]
        return try JSONDecoder().decode(CardAnswers.self, from: await send(bridgeRequest("/inbox/answers?" + (parts.percentEncodedQuery ?? ""))))
    }

    func markInbox(session: String, unread: Bool) async throws {
        let fields: [String: Any] = ["profile": profile, "session": session, "unread": unread]
        try await bridgePost("/inbox/read", body: JSONSerialization.data(withJSONObject: fields))
    }

    /// `started` says the Mac began this one by push, so it ends it if the turn is already over.
    func registerLiveActivity(session: String, token: String, started: Bool = false) async throws {
        let sandbox = PushEnvironment.isSandbox
        let fields: [String: Any] = ["profile": profile, "session": session, "token": token, "sandbox": sandbox,
                                     "topic": AppIdentity.id, "started": started]
        try await bridgePost("/live/register", body: JSONSerialization.data(withJSONObject: fields))
    }

    /// Tells the Mac this chat is on screen, so it skips the push for a reply you're already watching.
    func presence(session: String, visible: Bool) async throws {
        try await bridgePost("/presence", body: JSONSerialization.data(withJSONObject: ["session": session, "visible": visible]))
    }

    /// Where this chat was left, written on the Mac. The first ask for a state of the chat takes a few seconds.
    func recap(session: String) async throws -> ChatRecap {
        var request = try bridgeRequest("/recap?profile=\(profile)&session=\(session)")
        request.timeoutInterval = 150
        return try JSONDecoder().decode(ChatRecap.self, from: await send(request))
    }

    /// Whether words about to go to the Apple Watch are about a private project. Nil from a bridge too old to say.
    func isPrivate(session: String, texts: [String], titles: [String]) async throws -> Bool? {
        struct Answer: Decodable { let `private`: Bool }
        let fields: [String: Any] = ["profile": profile, "session": session, "texts": texts, "titles": titles]
        do {
            return try JSONDecoder().decode(Answer.self, from: await bridgePost("/private-check", body: JSONSerialization.data(withJSONObject: fields))).private
        } catch let error as APIError where error.status == 404 {
            return nil
        }
    }

    /// What you might send next, or nothing when the Mac has no good one.
    func nextMessage(session: String) async throws -> NextMessage.Answer {
        var request = try bridgeRequest("/next-message?profile=\(profile)&session=\(session)")
        request.timeoutInterval = 25
        return try JSONDecoder().decode(NextMessage.Answer.self, from: await send(request))
    }

    func nextMessageSettings() async throws -> NextMessage.Settings {
        try JSONDecoder().decode(NextMessage.Settings.self, from: await send(bridgeRequest("/next-message/settings")))
    }

    /// The model that writes suggestions for every bot, or nil for each bot's own.
    func setNextMessageModel(_ id: String?) async throws -> NextMessage.Settings {
        var request = try bridgeRequest("/next-message/settings")
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: ["model": id ?? NSNull()] as [String: Any])
        return try JSONDecoder().decode(NextMessage.Settings.self, from: await send(request))
    }

    func setSuggestsNext(_ on: Bool) async throws {
        try await bridgePost("/bots/\(profile)", body: JSONSerialization.data(withJSONObject: ["nextMessage": on]))
    }

    /// The summary above Home's search field. Asking is also what has the Mac write a new one when due.
    func overview() async throws -> InboxOverview {
        try JSONDecoder().decode(InboxOverview.self, from: await send(bridgeRequest("/overview")))
    }

    /// Changes what the summary reads, or with no fields asks for a new one now.
    func changeOverview(_ fields: Data?) async throws -> InboxOverview {
        var request = try bridgeRequest(fields == nil ? "/overview/refresh" : "/overview/settings")
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = fields ?? Data("{}".utf8)
        return try JSONDecoder().decode(InboxOverview.self, from: await send(request))
    }

    func speechStatus() async throws -> SpeechStatus {
        try JSONDecoder().decode(SpeechStatus.self, from: await send(bridgeRequest("/speech")))
    }

    /// The text as sound, spoken by a voice on the Mac ("mac") or by OpenAI ("openai").
    func speech(_ text: String, voice: String) async throws -> Data {
        var request = try bridgeRequest("/speech")
        request.httpMethod = "POST"
        request.timeoutInterval = 120
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: ["text": text, "voice": voice])
        return try await send(request)
    }

    /// `changed` names the switches the owner just moved. The Mac saves only those, because the rest are
    /// this copy's own idea of switches every copy shares. All of them still go along for an older bridge.
    func saveIntegrations(_ settings: [String: Bool], changed: [String]) async throws {
        var fields: [String: Any] = settings
        fields["changed"] = changed
        try await bridgePost("/integrations", body: JSONSerialization.data(withJSONObject: fields))
    }

    /// The switches as the Mac holds them. A bridge before 0.33.5 has no answer.
    func integrations() async throws -> [String: Bool] {
        try JSONDecoder().decode([String: Bool].self, from: await send(bridgeRequest("/integrations")))
    }

    func linkRules() async throws -> [LinkRule] {
        try JSONDecoder().decode(LinkRules.self, from: await send(bridgeRequest("/links"))).rules
    }

    /// What one Gmail message says, for a card that's only a notice about it. `auto` when it's asked for only by being
    /// on screen, which the Mac refuses with a 409 while Mail is off in Watching.
    func mailMessage(account: String, id: String, auto: Bool) async throws -> MailPreview {
        var parts = URLComponents()
        parts.queryItems = [URLQueryItem(name: "account", value: account), URLQueryItem(name: "id", value: id),
                            URLQueryItem(name: "auto", value: auto ? "1" : "0")]
        return try JSONDecoder().decode(MailPreview.self, from: await send(bridgeRequest("/mail/message?" + (parts.percentEncodedQuery ?? ""))))
    }

    /// The email made ready: a summary, its whole text, and a drafted reply or why none is needed. Slow the first
    /// time, while the Mac reads it.
    func mailNote(account: String, id: String, auto: Bool) async throws -> MailNoteData {
        var parts = URLComponents()
        parts.queryItems = [URLQueryItem(name: "account", value: account), URLQueryItem(name: "id", value: id),
                            URLQueryItem(name: "auto", value: auto ? "1" : "0")]
        var request = try bridgeRequest("/mail/note?" + (parts.percentEncodedQuery ?? ""))
        request.timeoutInterval = 120
        return try JSONDecoder().decode(MailNoteData.self, from: await send(request))
    }

    func mailAccounts(auto: Bool = false) async throws -> [MailAccount] {
        try JSONDecoder().decode(MailAccounts.self, from: await send(bridgeRequest("/mail/accounts" + (auto ? "?auto=1" : "")))).accounts
    }

    /// Returns Gmail's ID for the sent message.
    func sendMail(_ fields: [String: String]) async throws -> String {
        var request = try bridgeRequest("/mail/send")
        request.httpMethod = "POST"
        request.timeoutInterval = 60
        request.httpBody = try JSONSerialization.data(withJSONObject: fields)
        return try JSONDecoder().decode(MailReceipt.self, from: await send(request)).id
    }

    /// The Google accounts on the Mac that can hold a meeting.
    func calendarAccounts() async throws -> [String] {
        try JSONDecoder().decode(CalendarAccounts.self, from: await send(bridgeRequest("/calendar/accounts"))).accounts
    }

    /// Creates the event in Google Calendar, which emails the guests.
    func sendInvite(_ fields: Data) async throws -> InviteReceipt {
        var request = try bridgeRequest("/calendar/invite")
        request.httpMethod = "POST"
        request.timeoutInterval = 60
        request.httpBody = fields
        return try JSONDecoder().decode(InviteReceipt.self, from: await send(request))
    }

    func upload(_ data: Data, name: String) async throws -> String {
        let safe = name.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? "file"
        var request = try bridgeRequest("/uploads?name=\(safe)")
        request.httpMethod = "POST"
        request.timeoutInterval = 120
        request.httpBody = data
        return try JSONDecoder().decode(UploadResult.self, from: await send(request)).path
    }

    func file(at path: String) async throws -> Data {
        let safe = path.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
        return try await send(bridgeRequest("/file?path=\(safe)"))
    }

    func groups() async throws -> [GroupRoom] {
        try JSONDecoder().decode(GroupList.self, from: await send(bridgeRequest("/groups"))).groups
    }

    func groupLog(_ room: String, since: Int) async throws -> [GroupEvent] {
        try JSONDecoder().decode(GroupLog.self, from: await send(bridgeRequest("/groups/\(room)/log?since=\(since)"))).events
    }

    func createGroup(name: String, members: [String]) async throws -> GroupRoom {
        var request = try bridgeRequest("/groups")
        request.httpMethod = "POST"
        request.httpBody = try JSONSerialization.data(withJSONObject: ["name": name, "members": members] as [String: Any])
        return try JSONDecoder().decode(GroupRoom.self, from: await send(request))
    }

    func sendToGroup(_ room: String, text: String) async throws {
        try await bridgePost("/groups/\(room)/send", body: JSONSerialization.data(withJSONObject: ["text": text]))
    }

    func groupAction(_ room: String, _ action: String) async throws {
        try await bridgePost("/groups/\(room)/\(action)", body: Data("{}".utf8))
    }

    func details() async throws -> BotDetails {
        try JSONDecoder().decode(BotDetails.self, from: await send(bridgeRequest("/bots/\(profile)")))
    }

    func macUpdate() async throws -> MacUpdate {
        try JSONDecoder().decode(MacUpdate.self, from: await send(bridgeRequest("/updates/mac")))
    }

    func downloadMacUpdate() async throws -> Data {
        var request = try bridgeRequest("/updates/mac/download")
        request.timeoutInterval = 300
        return try await send(request)
    }

    func saveCall(_ record: CallRecord) async throws {
        var fields = try JSONSerialization.jsonObject(with: JSONEncoder().encode(record)) as? [String: Any] ?? [:]
        fields["profile"] = profile
        try await bridgePost("/calls", body: JSONSerialization.data(withJSONObject: fields))
    }

    func calls(session: String) async throws -> [CallRecord] {
        try JSONDecoder().decode(CallList.self, from: await send(bridgeRequest("/calls?profile=\(profile)&session=\(session)"))).calls
    }

    func search(_ text: String) async throws -> [SearchHit] {
        let query = text.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
        return try JSONDecoder().decode(SearchHits.self, from: await send(bridgeRequest("/search?q=\(query)"))).hits
    }

    // MARK: Connectors

    /// Hermes's own archive flag, which Desktop shows too. An archived session leaves the session list.
    func setArchived(session: String, _ archived: Bool) async throws {
        _ = try await send(request("/api/sessions/\(session)", method: "PATCH", json: ["archived": archived]))
    }

    /// Archived sessions, from the bridge, since Hermes's API never lists them.
    func archivedSessions() async throws -> [SessionInfo] {
        struct List: Decodable { let sessions: [SessionInfo] }
        return try JSONDecoder().decode(List.self, from: await send(bridgeRequest("/sessions/archived?profile=\(profile)"))).sessions
    }

    func connectors() async throws -> [Connector] {
        try JSONDecoder().decode(ConnectorList.self, from: await send(bridgeRequest("/connectors?profile=\(profile)"))).connectors
    }

    private func connectorPost(_ action: String, _ fields: [String: String]) async throws -> Data {
        var request = try bridgeRequest("/connectors/\(action)")
        request.httpMethod = "POST"
        request.timeoutInterval = 60
        request.httpBody = try JSONSerialization.data(withJSONObject: fields.merging(["profile": profile]) { $1 })
        return try await send(request)
    }

    func connectorCatalog() async throws -> [CatalogConnector] {
        try JSONDecoder().decode(ConnectorCatalog.self, from: await send(bridgeRequest("/connectors/catalog?profile=\(profile)"))).catalog
    }

    func addPresetConnector(_ name: String) async throws {
        var request = try bridgeRequest("/connectors/add")
        request.httpMethod = "POST"
        request.timeoutInterval = 60
        request.httpBody = try JSONSerialization.data(withJSONObject: ["profile": profile, "name": name, "preset": true])
        _ = try await send(request)
    }

    func addConnector(name: String, url: String, auth: String, key: String?) async throws {
        _ = try await connectorPost("add", ["name": name, "url": url, "auth": auth, "key": key ?? ""])
    }

    func removeConnector(_ name: String) async throws { _ = try await connectorPost("remove", ["name": name]) }

    func testConnector(_ name: String) async throws -> ConnectorTest {
        try JSONDecoder().decode(ConnectorTest.self, from: await connectorPost("test", ["name": name]))
    }

    func startConnectorSignIn(_ name: String) async throws -> ConnectorSignIn {
        try JSONDecoder().decode(ConnectorSignIn.self, from: await connectorPost("signin", ["name": name]))
    }

    func finishConnectorSignIn(_ name: String, session: String, answer: [String: String]) async throws {
        _ = try await connectorPost("finish", answer.merging(["name": name, "session": session]) { $1 })
    }

    func pollConnectorSignIn(_ name: String, session: String) async throws -> ConnectorPoll {
        let path = "/connectors/poll?profile=\(profile)&name=\(name)&session=\(session)"
        return try JSONDecoder().decode(ConnectorPoll.self, from: await send(bridgeRequest(path)))
    }

    func helperJobs(detail: String? = nil) async throws -> HelperJobs {
        let path = detail.map { "/bots/\(profile)/jobs/\($0)" } ?? "/bots/\(profile)/jobs"
        return try JSONDecoder().decode(HelperJobs.self, from: await send(bridgeRequest(path)))
    }

    func memory() async throws -> BotMemory {
        try JSONDecoder().decode(BotMemory.self, from: await send(bridgeRequest("/bots/\(profile)/memory")))
    }

    func botFiles() async throws -> [BotFile] {
        try JSONDecoder().decode(BotFileList.self, from: await send(bridgeRequest("/bots/\(profile)/files"))).files
    }

    func botFile(_ path: String) async throws -> BotFileContent {
        var query = URLComponents()
        query.queryItems = [URLQueryItem(name: "path", value: path)]
        let encoded = query.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B") ?? ""
        return try JSONDecoder().decode(BotFileContent.self, from: await send(bridgeRequest("/bots/\(profile)/file?\(encoded)")))
    }

    /// Returns the new version. A 409 means the file changed since `version` was read.
    func saveBotFile(_ path: String, content: String, version: String) async throws -> String {
        var request = try bridgeRequest("/bots/\(profile)/file")
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: ["path": path, "content": content, "version": version])
        return try JSONDecoder().decode(BotFileSaved.self, from: await send(request)).version
    }

    func achievements() async throws -> AchievementList {
        var request = try bridgeRequest("/achievements")
        request.timeoutInterval = 60
        return try JSONDecoder().decode(AchievementList.self, from: await send(request))
    }

    func growth() async throws -> BotGrowth {
        try JSONDecoder().decode(BotGrowth.self, from: await send(bridgeRequest("/bots/\(profile)/growth")))
    }

    func faces(seed: String?) async throws -> FaceSet {
        var request = try bridgeRequest("/faces?profile=\(profile)&seed=\(seed ?? "")")
        request.timeoutInterval = 25
        return try JSONDecoder().decode(FaceSet.self, from: await send(request))
    }

    /// Sets Hermes' hide flag for this bot, the same one Hermes Desktop uses.
    func setHidden(_ hidden: Bool) async throws {
        try await bridgePost("/bots/\(profile)", body: JSONSerialization.data(withJSONObject: ["hidden": hidden]))
    }

    func setVoicePrefs(_ prefs: VoicePrefs) async throws {
        try await bridgePost("/bots/\(profile)", body: JSONSerialization.data(
            withJSONObject: ["voiceCalls": prefs.calls, "voiceContext": prefs.shareContext]))
    }

    func saveProfile(title: String?, description: String?) async throws {
        var fields: [String: String] = [:]
        fields["title"] = title
        fields["description"] = description
        try await bridgePost("/bots/\(profile)", body: JSONSerialization.data(withJSONObject: fields))
    }

    func saveFace(seed: String, kind: String) async throws {
        try await bridgePost("/bots/\(profile)/face",
                             body: JSONSerialization.data(withJSONObject: ["seed": seed, "kind": kind]))
    }

    func saveAvatar(_ image: Data) async throws {
        try await bridgePost("/bots/\(profile)/avatar", body: image, type: "image/png")
    }

    func configuredModels() async throws -> [ConfiguredModel] {
        try JSONDecoder().decode(ConfiguredModels.self, from: await send(bridgeRequest("/models/configured"))).models
    }

    func modelOptions() async throws -> ModelOptions { try await get("/api/model/options") }

    private func changeModel(_ path: String, fields: [String: Any]) async throws -> ModelChange {
        var request = try bridgeRequest(path)
        request.httpMethod = "POST"
        request.httpBody = try JSONSerialization.data(withJSONObject: fields)
        return try JSONDecoder().decode(ModelChange.self, from: await send(request))
    }

    func setModel(_ model: String, provider: String, confirm: Bool) async throws -> ModelChange {
        try await changeModel("/bots/\(profile)/model", fields: ["model": model, "provider": provider, "confirm": confirm])
    }

    func setDefaultModel(_ model: String, provider: String, confirm: Bool, all: Bool) async throws -> ModelChange {
        try await changeModel("/models/default", fields: ["model": model, "provider": provider, "confirm": confirm, "all": all])
    }

    func controls(session: String) async throws -> ChatControls {
        try JSONDecoder().decode(ChatControls.self, from: await send(bridgeRequest("/controls?profile=\(profile)&session=\(session)")))
    }

    /// `include` is the jobs an Allow keeps, for an approval that lists several.
    func respond(session: String, control: PendingControl, choice: String?, answer: String?, include: [Int]? = nil) async throws {
        var fields: [String: Any] = ["profile": profile, "session": session, "kind": control.kind,
                                     "prompt": control.promptId, "generation": control.executionGeneration]
        fields["choice"] = choice
        fields["answer"] = answer
        fields["include"] = include
        try Self.checkTaken(await bridgePost("/controls/respond", body: JSONSerialization.data(withJSONObject: fields)))
    }

    /// Allow or Deny from a notification, with what the push carried.
    func respondToApproval(session: String, prompt: String, generation: Int, choice: String) async throws {
        let fields: [String: Any] = ["profile": profile, "session": session, "kind": "approval", "prompt": prompt,
                                     "generation": generation, "choice": choice]
        try Self.checkTaken(await bridgePost("/controls/respond", body: JSONSerialization.data(withJSONObject: fields)))
    }

    /// Hermes's word on a message handed to the running turn.
    struct Correction: Sendable {
        var status: String?
        /// False when Hermes says that no agent ever saw it. A plain "rejected" can come after it was delivered.
        var delivered: Bool?

        var isTaken: Bool { status == "queued" || status == "redirected" }
        /// The only answer after which the same words may be sent another way.
        var neverArrived: Bool { status == "rejected" && delivered == false }
    }

    func correct(session: String, verb: String, text: String) async throws -> Correction {
        var request = try bridgeRequest("/controls/correct")
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: ["profile": profile, "session": session, "verb": verb, "text": text])
        let data = try await send(request)
        let answer = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        return Correction(status: answer?["status"] as? String, delivered: answer?["delivered"] as? Bool)
    }

    struct BridgeUpdate: Decodable, Sendable {
        let installed: String?
        let latest: String?
        let available: Bool
        let canUpdate: Bool
        /// Whether the computer installs updates by itself. Nil from a bridge too old to.
        var auto: Bool?
        /// The computer tried this version by itself and it isn't running.
        var failed: Bool?
        /// Whether an update asked for here waits until nothing is running. Nil from a bridge that restarts at once.
        var waits: Bool?
        var request: PluginUpdateRequest?
    }

    func bridgeUpdate() async throws -> BridgeUpdate {
        try JSONDecoder().decode(BridgeUpdate.self, from: await send(bridgeRequest("/updates/bridge")))
    }

    /// Asks for an update, or takes that back while it waits. Answers with how it stands, or nil from a bridge that has just
    /// started updating without waiting.
    func installBridgeUpdate(cancel: Bool = false) async throws -> PluginUpdateRequest? {
        struct Reply: Decodable { let request: PluginUpdateRequest? }
        let data = try await bridgePost(cancel ? "/updates/bridge/cancel" : "/updates/bridge", body: Data("{}".utf8))
        return try JSONDecoder().decode(Reply.self, from: data).request
    }

    func stopTurn(session: String) async throws {
        try await bridgePost("/controls/stop", body: JSONSerialization.data(withJSONObject: ["profile": profile, "session": session]))
    }

    private struct VoiceAnswer: Decodable {
        struct Transport: Decodable { let sdp: String? }
        let transport: Transport?
    }

    /// The Mac exchanges the offer, so the phone never holds a voice credential.
    /// `session` lets the Mac give the call this bot's character, memory and the real end of the chat.
    /// `context` is the phone's own short version, for a Mac whose setup is too old to do that.
    func startVoice(offer: String, billing: String, voice: String, instructions: String, context: String?,
                    session: String? = nil, status: String? = nil, reader: Bool = false) async throws -> String {
        var request = try bridgeRequest("/voice/session")
        request.httpMethod = "POST"
        request.timeoutInterval = 40
        var fields = ["sdp": offer, "billing": billing, "voice": voice, "instructions": instructions, "profile": profile]
        // Reading a note aloud, not a call: the Mac leaves the bot's character and memory out of it.
        if reader { fields["purpose"] = "read" }
        fields["context"] = context
        fields["session"] = session
        fields["status"] = status
        request.httpBody = try JSONSerialization.data(withJSONObject: fields)
        guard let sdp = try JSONDecoder().decode(VoiceAnswer.self, from: await send(request)).transport?.sdp else {
            throw APIError(status: 0, message: "The call couldn't start")
        }
        return sdp
    }

    struct LocalCallStart: Decodable, Sendable {
        let call: String
        let model: String?
    }

    struct LocalCallAnswer: Decodable, Sendable {
        let heard: String?
        let say: String
        let delegate: String?
        let audio: String?
        let timing: [String: Double]?

        var reply: CallReply {
            CallReply(heard: heard, say: say, delegate: delegate, audio: audio.flatMap { Data(base64Encoded: $0) }, timing: timing)
        }
    }

    /// A call heard and spoken on the Mac. The Mac builds the bot's background as it does for GPT-Live, and
    /// warms its model while the call connects.
    func startLocalCall(model: String?, instructions: String, context: String?, session: String?,
                        status: String?) async throws -> LocalCallStart {
        var request = try bridgeRequest("/voice/local/start")
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        var fields = ["profile": profile, "instructions": instructions]
        fields["model"] = model
        fields["context"] = context
        fields["session"] = session
        fields["status"] = status
        request.httpBody = try JSONSerialization.data(withJSONObject: fields)
        return try JSONDecoder().decode(LocalCallStart.self, from: await send(request))
    }

    /// One thing the caller said, as 16 kHz mono WAV.
    func localCallTurn(call: String, audio: Data) async throws -> CallReply {
        var components = URLComponents()
        components.queryItems = [URLQueryItem(name: "call", value: call)]
        var request = try bridgeRequest("/voice/local/turn" + (components.string ?? ""))
        request.httpMethod = "POST"
        request.timeoutInterval = 60
        request.setValue("audio/wav", forHTTPHeaderField: "Content-Type")
        request.httpBody = audio
        return try JSONDecoder().decode(LocalCallAnswer.self, from: await send(request)).reply
    }

    /// Progress, a result or a cue, for the call's model to put into words.
    func localCallSay(call: String, text: String) async throws -> CallReply {
        var request = try bridgeRequest("/voice/local/say")
        request.httpMethod = "POST"
        request.timeoutInterval = 60
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: ["call": call, "text": text])
        return try JSONDecoder().decode(LocalCallAnswer.self, from: await send(request)).reply
    }

    func endLocalCall(call: String) async throws {
        try await bridgePost("/voice/local/end", body: JSONSerialization.data(withJSONObject: ["call": call]))
    }

    /// One stretch of dictation, as 16 kHz mono WAV, written out by Hermes's speech-to-text on the Mac.
    /// `stillTalking` is a look at a sentence not finished yet: it isn't waited on for long, and in Low Data Mode
    /// it isn't sent at all.
    func dictate(audio: Data, stillTalking: Bool = false) async throws -> String {
        var request = try bridgeRequest("/dictation")
        request.httpMethod = "POST"
        request.timeoutInterval = stillTalking ? 5 : 30
        request.allowsConstrainedNetworkAccess = !stillTalking
        request.setValue("audio/wav", forHTTPHeaderField: "Content-Type")
        request.httpBody = audio
        return try JSONDecoder().decode(DictationResult.self, from: await send(request)).text
    }

    /// What was dictated, read again by the call's model on the Mac and handed back tidied: punctuation, numbers
    /// and the corrections said out loud. The words as they were when the Mac set its version aside.
    func tidyDictation(_ text: String) async throws -> String {
        var request = try bridgeRequest("/dictation/tidy")
        request.httpMethod = "POST"
        request.timeoutInterval = 10
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: ["text": text])
        return try JSONDecoder().decode(DictationResult.self, from: await send(request)).text
    }

    /// Has the Mac load the model that tidies, while the person is still talking: after a quarter of an hour unused
    /// it takes about five seconds to load. A Mac with an older Hermit answers with no text and does nothing.
    func wakeTidy() async throws {
        var request = try bridgeRequest("/dictation/tidy")
        request.httpMethod = "POST"
        request.timeoutInterval = 10
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: ["text": "", "wake": true])
        _ = try await send(request)
    }

    /// Whether the Mac can write out dictation. `check` also wakes its hearing, so the first words don't wait.
    func dictationStatus(check: Bool) async throws -> DictationStatus {
        try JSONDecoder().decode(DictationStatus.self,
                                 from: await send(bridgeRequest("/dictation/status" + (check ? "?check=1" : ""))))
    }

    func voiceStatus() async throws -> VoiceStatus {
        try JSONDecoder().decode(VoiceStatus.self, from: await send(bridgeRequest("/voice/status")))
    }

    /// Stored on the Mac, never on the phone. An empty key removes it.
    func saveVoiceKey(_ key: String) async throws {
        try await bridgePost("/voice/key", body: JSONSerialization.data(withJSONObject: ["key": key]))
    }

    func bridgeStatus() async throws -> BridgeStatus {
        try JSONDecoder().decode(BridgeStatus.self, from: await send(bridgeRequest("/status")))
    }

    /// Nil from a bridge too old to look.
    func hermesHealth() async throws -> HermesHealth? { try await fromNewerBridge("/hermes-health") }

    /// Nil from a bridge that can't restart Hermes.
    func hermesRestart() async throws -> HermesRestart? { try await fromNewerBridge("/hermes-restart") }

    /// Nil from a bridge that can't say who may message a bot.
    func hermesPeople() async throws -> HermesPeople? { try await fromNewerBridge("/hermes-people") }

    /// What a route answers, or nil from a bridge too old to have it. Hermes, its dashboard or a proxy can say 404 at the same
    /// address, as while the bridge restarts, and that's a failure. So a 404 counts only in the bridge's own words, and only
    /// while the bridge answers.
    private func fromNewerBridge<T: Decodable>(_ path: String) async throws -> T? {
        do {
            return try JSONDecoder().decode(T.self, from: await send(bridgeRequest(path)))
        } catch let error as APIError where error.status == 404 && error.message == "not found" {
            _ = try await bridgeStatus()
            return nil
        }
    }

    /// Asks for a restart once nothing is running, or takes that back while it waits.
    func restartHermes(cancel: Bool = false) async throws -> HermesRestart {
        try JSONDecoder().decode(HermesRestart.self, from: await bridgePost(cancel ? "/hermes-restart/cancel" : "/hermes-restart", body: Data("{}".utf8)))
    }

    /// Approves one request, or removes one person. Answers with what may still let a removed person in.
    func answerPerson(_ person: HermesPeople.Person, approve: Bool) async throws -> String? {
        struct Answer: Decodable { var ok: Bool?, still: String? }
        let fields = ["action": approve ? "approve" : "remove", "profile": person.profile, "id": person.id]
        let data = try await bridgePost("/hermes-people", body: JSONSerialization.data(withJSONObject: fields))
        // Something else at the same address can say 200 to anything.
        guard let answer = try? JSONDecoder().decode(Answer.self, from: data), answer.ok == true else {
            throw APIError(status: 200, message: "Hermes didn't say whether that worked. Check the list before you try again.")
        }
        return answer.still
    }

    func registerDevice(token: String, sandbox: Bool, muted: [String], mutedRoutines: [String] = [],
                        mutedUntil: [String: Double] = [:], callToken: String? = nil, botsCanCall: Bool = false,
                        ringingRoutines: [String] = [], loudRoutines: [String] = [], liveToken: String? = nil,
                        locked: Bool = false) async throws {
        var request = try bridgeRequest("/devices")
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        var fields: [String: Any] = ["token": token, "sandbox": sandbox, "topic": AppIdentity.id, "muted": muted,
                                     "muted_routines": mutedRoutines, "muted_until": mutedUntil, "push_key": PushKey.base64(),
                                     "rings": botsCanCall, "ringing_routines": ringingRoutines,
                                     "loud_routines": loudRoutines, "can": CardCopy.appCan]
        if let callToken { fields["voip_token"] = callToken }
        if let liveToken { fields["live_token"] = liveToken }
        // Hermit's lock is on here, so a Live Activity's start mustn't name the bot. An older bridge ignores it.
        if locked { fields["locked"] = true }
        request.httpBody = try JSONSerialization.data(withJSONObject: fields)
        _ = try await send(request)
    }

    /// A finished call's steps and timings, for the bridge's log. No words.
    func sendCallTrace(_ steps: [String]) async throws {
        var request = try bridgeRequest("/calls/trace")
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: ["profile": profile, "steps": steps])
        _ = try await send(request)
    }

    /// Rings this device through the bridge, the way a bot's call does.
    func testCall(callToken: String) async throws {
        var request = try bridgeRequest("/calls/test")
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: ["voip_token": callToken, "profile": profile])
        _ = try await send(request)
    }

    /// This bot's routines whose sessions archive themselves when a run finishes. Throws on an older bridge.
    func tidyRoutines() async throws -> Set<String> {
        struct List: Decodable { let routines: [String] }
        let data = try await send(try bridgeRequest("/routines/tidy?profile=\(profile)"))
        return Set(try JSONDecoder().decode(List.self, from: data).routines)
    }

    func setTidy(routine: String, _ on: Bool) async throws {
        var request = try bridgeRequest("/routines/tidy")
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: ["profile": profile, "routine": routine, "on": on])
        _ = try await send(request)
    }

    /// Live tokens and steps for a Bot Chat. Throws if the bridge isn't running, so callers fall back.
    func liveEvents(session: String) -> AsyncThrowingStream<LiveEvent, Error> {
        let source = self
        return AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    var request = try source.bridgeRequest("/events?profile=\(source.profile)&session=\(session)")
                    request.timeoutInterval = 60
                    if DemoServer.handles(request) { return continuation.finish() }
                    let (bytes, response) = try await ServerTransport.session.bytes(for: request)
                    try HermesAPI.passProxy(response, for: request)
                    let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                    guard status == 200 else { throw APIError(status: status, message: "Live updates unavailable") }
                    for try await line in bytes.lines where line.hasPrefix("data:") {
                        let payload = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
                        if let event = try? JSONDecoder().decode(LiveEvent.self, from: Data(payload.utf8)) {
                            continuation.yield(event)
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

    func toolsets() async throws -> [Toolset] {
        let list: ToolsetList = try await get("/v1/toolsets")
        return list.data
    }

    /// Hermes wraps the list, like its other lists. Decoding a bare array here never worked.
    func skills() async throws -> [Skill] {
        struct List: Decodable { let data: [Skill] }
        let list: List = try await get("/v1/skills")
        return list.data
    }

    /// Where to load a mini app from. The address carries its own permission, which lasts two hours, so
    /// the web view never needs this bot's key.
    func openMiniApp(_ name: String) async throws -> (url: URL, title: String) {
        var request = try bridgeRequest("/bots/\(profile)/apps/\(name)/open")
        request.httpMethod = "POST"
        request.httpBody = Data("{}".utf8)
        let ticket = try JSONDecoder().decode(MiniAppTicket.self, from: await send(request))
        let root = baseURL.absoluteString.hasSuffix("/") ? String(baseURL.absoluteString.dropLast()) : baseURL.absoluteString
        guard let url = URL(string: root + "/app" + ticket.path) else { throw APIError(status: 0, message: "That mini app's address isn't valid.") }
        return (url, ticket.title)
    }

    /// This bot's mini apps, for Settings. A chat gets the same list with its controls.
    func miniApps() async throws -> [MiniApp] {
        struct List: Decodable { let apps: [MiniApp] }
        return try JSONDecoder().decode(List.self, from: await send(try bridgeRequest("/bots/\(profile)/apps"))).apps
    }

    /// A mini app's server: its state, what it runs and which secrets it asks for.
    func miniAppServer(_ app: String) async throws -> MiniAppServer {
        try JSONDecoder().decode(MiniAppServer.self, from: await send(try bridgeRequest("/bots/\(profile)/apps/\(app)/server")))
    }

    /// Lets the Mac run a mini app's server, or stops it.
    func allowMiniAppServer(_ app: String, _ allow: Bool, mark: String? = nil) async throws -> MiniAppServer {
        try await miniAppPost("/bots/\(profile)/apps/\(app)/server", ["allow": allow, "mark": mark ?? ""])
    }

    /// Saves a secret a mini app's server asked for, on the Mac. It's never sent back.
    func addMiniAppSecret(_ app: String, name: String, value: String) async throws -> MiniAppServer {
        try await miniAppPost("/bots/\(profile)/apps/\(app)/secret", ["name": name, "value": value])
    }

    private func miniAppPost(_ path: String, _ fields: [String: any Sendable]) async throws -> MiniAppServer {
        var request = try bridgeRequest(path)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: fields)
        return try JSONDecoder().decode(MiniAppServer.self, from: await send(request))
    }

    /// This bot's status bar setup.
    func bar() async throws -> BarSettings {
        try JSONDecoder().decode(BarSettings.self, from: await send(try bridgeRequest("/bots/\(profile)/bar")))
    }

    /// Changes the setup and returns it as it now stands. Send only the fields that change.
    func changeBar(_ fields: [String: any Sendable]) async throws -> BarSettings {
        var request = try bridgeRequest("/bots/\(profile)/bar")
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: fields)
        return try JSONDecoder().decode(BarSettings.self, from: await send(request))
    }

    /// A mini app setting values on its bot's status bar. An empty value removes that name.
    func setBarValues(app: String, values: [String: String]) async throws {
        try await bridgePost("/bots/\(profile)/bar/values", body: JSONSerialization.data(withJSONObject: ["app": app, "set": values]))
    }

    // MARK: Hermes's own controls for one chat, through the Mac

    /// One of the chat controls the Mac allows: slash commands, undo, thinking effort, context and helpers.
    func sessionControl<Reply: Decodable>(_ action: String, session: String, fields: [String: any Sendable] = [:],
                                          timeout: TimeInterval = 30) async throws -> Reply {
        var request = try bridgeRequest("/controls/session")
        request.httpMethod = "POST"
        request.timeoutInterval = timeout
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        var body: [String: any Sendable] = fields
        body["profile"] = profile
        body["session"] = session
        body["action"] = action
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        return try JSONDecoder().decode(Reply.self, from: await send(request))
    }

    /// `deliver` "bot-chat" posts the result in the bot's chat, where it notifies. Left out, Hermes keeps it to itself.
    func createJob(name: String, schedule: String, prompt: String, deliver: String? = nil) async throws {
        var fields = ["name": name, "schedule": schedule, "prompt": prompt]
        if let deliver { fields["deliver"] = deliver }
        _ = try await send(request("/api/jobs", method: "POST", json: fields))
    }

    /// Changes only what's given.
    func updateJob(_ id: String, name: String? = nil, schedule: String? = nil, prompt: String? = nil, deliver: String? = nil) async throws {
        let fields = ["name": name, "schedule": schedule, "prompt": prompt, "deliver": deliver].compactMapValues { $0 }
        _ = try await send(request("/api/jobs/\(id)", method: "PATCH", json: fields))
    }

    func deleteJob(_ id: String) async throws {
        _ = try await send(request("/api/jobs/\(id)", method: "DELETE"))
    }

    /// Hermes leaves out routines that are switched off unless asked for them with `includingOff`.
    func jobs(includingOff: Bool = false) async throws -> [Job] {
        let list: JobList = try await get("/api/jobs" + (includingOff ? "?include_disabled=true" : ""))
        return list.jobs
    }

    func job(_ id: String, action: String) async throws {
        _ = try await send(request("/api/jobs/\(id)/\(action)", method: "POST", json: [:]))
    }
}

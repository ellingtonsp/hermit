import Foundation

/// The demo's made-up Mac. `HermesAPI` hands it every request for the demo's address and it answers from
/// `DemoFixtures`, so each screen loads the way it would with a real Hermes and nothing leaves the device.
/// What you change in a demo, such as a paused routine or a closed Tidings card, is kept here until the
/// demo is entered again.
enum DemoServer {
    /// `.invalid` can never be a real host, so a request that slipped past would fail rather than arrive.
    static let host = "demo.hermit.invalid"
    static let baseURL = URL(string: "https://demo.hermit.invalid")!

    static func handles(_ request: URLRequest) -> Bool { request.url?.host() == host }

    /// Back to the fixtures, for a fresh demo.
    static func reset() {
        box.lock.withLock { box.memory = Memory() }
    }

    /// The answer a Mac would give. An unknown read is "not found", and an unknown write is taken and ignored.
    static func answer(_ request: URLRequest) throws -> Data {
        guard let call = Call(request) else { throw missing }
        return try box.lock.withLock {
            let found = call.bridge ? try bridge(call, &box.memory) : try gateway(call, &box.memory)
            if let data = found as? Data { return data }
            if let found { return try JSONSerialization.data(withJSONObject: found) }
            if call.method == "GET" { throw missing }
            return Data("{}".utf8)
        }
    }

    /// The page a demo mini app shows, since there's no Mac to load it from.
    static func page(for address: URL) -> String {
        let parts = address.pathComponents
        guard parts.count >= 3 else { return "" }
        return DemoFixtures.page(profile: parts[parts.count - 3], app: parts[parts.count - 2])
    }

    private static var missing: APIError { APIError(status: 404, message: DemoNotice.text) }
    /// For what a demo can't do at all, such as signing in to a service or starting a call.
    private static var cannot: APIError { APIError(status: 501, message: DemoNotice.text) }

    // MARK: A request, taken apart

    private struct Call {
        let method: String
        /// True for the Mac bridge under `/app`, false for Hermes's own API.
        let bridge: Bool
        let path: [String]
        let query: [String: String]
        let fields: [String: Any]
        /// From `/p/<profile>` for Hermes's API, and from the query or the body for the bridge.
        let profile: String

        init?(_ request: URLRequest) {
            guard let url = request.url, let parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
            method = (request.httpMethod ?? "GET").uppercased()
            var path = parts.path.split(separator: "/").map(String.init)
            bridge = path.first == "app"
            if bridge { path.removeFirst() }
            var named: String?
            if path.count >= 2, path[0] == "p" {
                named = path[1]
                path.removeFirst(2)
            }
            self.path = path
            query = Dictionary((parts.queryItems ?? []).map { ($0.name, $0.value ?? "") }) { first, _ in first }
            fields = request.httpBody.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } ?? [:]
            profile = named ?? query["profile"] ?? fields["profile"] as? String ?? "default"
        }

        var route: String { path.joined(separator: "/") }
        func text(_ name: String) -> String? { fields[name] as? String }
    }

    // MARK: What a demo has changed

    private struct Routine {
        let id: String
        var name: String
        var cron: String
        var prompt: String
        var paused: Bool
        var lastRun: Date
        var deliver = "bot-chat"
    }

    private struct File {
        let path: String
        var content: String
        var version = 1
    }

    private struct Bar {
        var show = true
        var sources = ["bot": true, "feed": true, "app": true]
        var order: [String] = []
        var hidden: Set<String> = []
        var every = 1800
        var feedRemoved = false
    }

    private struct Memory {
        var overrides: [String: [String: Any]] = [:]
        var routines: [String: [Routine]] = [:]
        var files: [String: [File]] = [:]
        var connectors: [String: [[String: Any]]] = [:]
        var bars: [String: Bar] = [:]
        var tidings = DemoFixtures.tidingsDefaults()
        var closed: Set<String> = []
        var ratings: [String: [String: Any]] = [:]
        var lookingUntil: Date?
        var ran = Date().addingTimeInterval(-1500)
        var looked = false
        /// Chats whose waiting question has been answered.
        var answered: Set<String> = []
        /// Cards answered or put away.
        var closedCards: Set<String> = []
        var defaultModel = (model: "northwind-large", provider: "northwind")
        /// When a restart was asked for, or nil once that was cancelled.
        var restartAsked: Date?
        var people = DemoFixtures.people()
        var counter = 0

        mutating func next() -> Int {
            counter += 1
            return counter
        }

        mutating func routines(_ profile: String) -> [Routine] {
            if let known = routines[profile] { return known }
            let made = DemoFixtures.profile(profile).routines.enumerated().map { index, routine in
                Routine(id: "demo-\(profile)-routine-\(index + 1)", name: routine.name, cron: routine.cron, prompt: routine.prompt,
                        paused: routine.paused, lastRun: Date().addingTimeInterval(-86_400), deliver: routine.deliver)
            }
            routines[profile] = made
            return made
        }

        mutating func files(_ profile: String) -> [File] {
            if let known = files[profile] { return known }
            let base = DemoFixtures.profile(profile)
            let made = [File(path: "SOUL.md", content: base.soul),
                        File(path: "memories/MEMORY.md", content: base.notes.joined(separator: "\n§\n")),
                        File(path: "memories/USER.md", content: DemoFixtures.aboutAlex.joined(separator: "\n§\n"))]
                + base.skills.map { File(path: $0.path, content: $0.document) }
            files[profile] = made
            return made
        }

        mutating func connectors(_ profile: String) -> [[String: Any]] {
            if let known = connectors[profile] { return known }
            let made = DemoFixtures.connectors(for: profile)
            connectors[profile] = made
            return made
        }

        func model(_ profile: String) -> (model: String, provider: String) {
            let base = DemoFixtures.profile(profile)
            return (overrides[profile]?["model"] as? String ?? base.model, overrides[profile]?["provider"] as? String ?? base.provider)
        }

        func title(_ profile: String) -> String {
            overrides[profile]?["title"] as? String ?? DemoFixtures.profile(profile).title
        }
    }

    private final class Box: @unchecked Sendable {
        let lock = NSLock()
        var memory = Memory()
    }

    private static let box = Box()

    // MARK: Hermes's own API, under /p/<profile>

    private static func gateway(_ call: Call, _ memory: inout Memory) throws -> Any? {
        let profile = call.profile, path = call.path
        switch (call.method, call.route) {
        case ("GET", "v1/capabilities"):
            return ["model": memory.model(profile).model]
        case ("GET", "v1/toolsets"):
            let enabled = DemoFixtures.profile(profile).toolsets
            return ["data": DemoFixtures.tools.map { tool -> [String: Any] in
                ["name": tool.name, "label": tool.label, "description": tool.about, "enabled": enabled.contains(tool.name),
                 "configured": tool.name != "image" || enabled.contains("image"), "tools": tool.tools]
            }]
        case ("GET", "v1/skills"):
            return ["data": memory.files(profile).filter { $0.path.hasPrefix("skills/") }.map { file -> [String: Any] in
                ["name": skillName(file), "description": BotFileReading(path: file.path, content: file.content).description ?? "",
                 "category": "personal"]
            }]
        case ("GET", "api/model/options"):
            let current = memory.model(profile)
            return ["providers": DemoFixtures.models.map { ["slug": $0.provider, "name": $0.name, "authenticated": true, "models": $0.models] as [String: Any] },
                    "model": current.model, "provider": current.provider]
        case ("GET", "api/jobs"):
            return ["jobs": memory.routines(profile).map(job)]
        case ("POST", "api/jobs"):
            var list = memory.routines(profile)
            list.append(Routine(id: "demo-\(profile)-routine-new-\(memory.next())", name: call.text("name") ?? "Routine",
                                cron: call.text("schedule") ?? "0 8 * * *", prompt: call.text("prompt") ?? "", paused: false,
                                lastRun: Date(), deliver: call.text("deliver") ?? "local"))
            memory.routines[profile] = list
            return nil
        case ("GET", "api/sessions"):
            if call.query["title"] != nil { return ["data": [botChat(profile, memory)]] }
            return ["data": pastSessions(profile)]
        case ("POST", "api/sessions"):
            // A main bot's permanent chat is already there. Anything else is a new side chat.
            if call.text("title") == "Bot Chat" { return ["session": botChat(profile, memory)] }
            return ["session": ["id": "demo-\(profile)-side-\(memory.next())", "source": "api_server", "title": call.text("title") ?? "Chat",
                                "message_count": 0, "last_active": Date().timeIntervalSince1970] as [String: Any]]
        case ("POST", "v1/runs"):
            // The demo answers a message on the device, without a run.
            throw cannot
        default:
            break
        }
        if path.count >= 3, path[0] == "api", path[1] == "jobs" {
            var list = memory.routines(profile)
            guard let index = list.firstIndex(where: { $0.id == path[2] }) else { throw missing }
            switch (call.method, path.count == 4 ? path[3] : "") {
            case ("DELETE", ""): list.remove(at: index)
            case ("PATCH", ""), ("PUT", ""):
                list[index].name = call.text("name") ?? list[index].name
                list[index].cron = call.text("schedule") ?? list[index].cron
                list[index].prompt = call.text("prompt") ?? list[index].prompt
                list[index].deliver = call.text("deliver") ?? list[index].deliver
            case ("POST", "pause"): list[index].paused = true
            case ("POST", "resume"): list[index].paused = false
            case ("POST", "run"): list[index].lastRun = Date()
            default: break
            }
            memory.routines[profile] = list
            return nil
        }
        if call.method == "GET", path.count >= 3, path[0] == "api", path[1] == "sessions" {
            if path.count == 3 {
                if path[2] == "demo-\(profile)" { return ["session": botChat(profile, memory)] }
                guard let session = pastSessions(profile).first(where: { $0["id"] as? String == path[2] }) else { throw missing }
                return ["session": session]
            }
            // Only earlier conversations are kept here. A bot's own chat is written by the app in a demo.
            if path[3] == "messages", let rows = pastMessages(profile, session: path[2]) { return ["data": rows] }
            throw missing
        }
        if call.method == "GET", path.count == 3, path[0] == "v1", path[1] == "runs" {
            return ["status": "completed", "output": "", "pending_controls": []] as [String: Any]
        }
        return nil
    }

    // MARK: The Mac bridge, under /app

    private static func bridge(_ call: Call, _ memory: inout Memory) throws -> Any? {
        let path = call.path, get = call.method == "GET"
        let now = Date().timeIntervalSince1970
        if path.first == "bots", path.count >= 2 { return try bot(path[1], Array(path.dropFirst(2)), call, &memory) }
        if path.first == "tidings" { return tidings(call, &memory) }
        if path.first == "connectors" { return try connectors(call, &memory) }
        switch (get, call.route) {
        case (true, "health"):
            return ["ok": true]
        case (true, "status"):
            return ["push": true, "hermes": ["version": "0.14.2", "compatible": true, "problem": NSNull()] as [String: Any]] as [String: Any]
        case (true, "hermes-health"):
            // One bot paused and one sign-in that's over, so the page has something to say.
            return ["checked": now, "bots": DemoData.bots.filter(\.usesBotChat).map { bot -> [String: Any] in
                let paused = bot.profile == "marketing"
                return ["profile": bot.profile, "name": bot.name, "answers": "yes", "fix": NSNull(), "pausedItself": paused, "pausedWithAll": false,
                        "resume": paused ? "hermes -p marketing resume" : NSNull()]
            }, "signIns": [["provider": "OpenAI Codex", "needed": true, "ended": false, "bots": ["devops"],
                            "command": "hermes -p devops auth add openai-codex --type oauth"]]] as [String: Any]
        case (_, "hermes-restart"), (false, "hermes-restart/cancel"):
            if call.route == "hermes-restart/cancel" { memory.restartAsked = nil } else if !get { memory.restartAsked = .now }
            // Waits for one bot, then restarts, each for a few seconds.
            let passed = memory.restartAsked.map { Date.now.timeIntervalSince($0) }
            let stage = passed.map { $0 < 8 ? "waiting" : $0 < 14 ? "restarting" : "back" }
            return ["can": stage == nil || stage == "back", "stage": stage ?? NSNull(), "since": now,
                    "bots": stage == "waiting" ? [["profile": "research", "name": "Research Lead"]] : [], "more": false, "apart": [String]()] as [String: Any]
        case (true, "hermes-people"):
            return ["known": true, "waiting": memory.people.waiting, "allowed": memory.people.allowed, "unread": [String]()] as [String: Any]
        case (false, "hermes-people"):
            let id = call.text("id"), approve = call.text("action") == "approve"
            if approve, let index = memory.people.waiting.firstIndex(where: { $0["id"] as? String == id }) {
                memory.people.allowed.insert(memory.people.waiting.remove(at: index).merging(["at": now]) { $1 }, at: 0)
            } else if !approve {
                memory.people.allowed.removeAll { $0["id"] as? String == id }
            }
            return ["ok": true]
        case (true, "bots"):
            return ["bots": DemoData.bots.filter(\.usesBotChat).map { bot -> [String: Any] in
                let changed = memory.overrides[bot.profile] ?? [:]
                return ["profile": bot.profile, "title": changed["title"] as? String ?? bot.name, "pinned": bot.pinned == true,
                        "hidden": changed["hidden"] as? Bool ?? false, "voiceCalls": changed["voiceCalls"] as? Bool ?? true,
                        "voiceContext": changed["voiceContext"] as? Bool ?? true,
                        "nextMessage": changed["nextMessage"] as? Bool ?? true]
            }]
        case (false, "bots"):
            throw cannot
        case (true, "updates/bridge"):
            return ["installed": "0.30.0", "latest": "0.30.0", "available": false, "canUpdate": true, "auto": false] as [String: Any]
        case (true, "voice/status"):
            return ["api": ["available": true, "reason": NSNull()] as [String: Any],
                    "subscription": ["available": false, "reason": "Not signed in on your Mac"] as [String: Any]]
        case (false, "voice/session"):
            throw cannot
        case (true, "speech"):
            return ["mac": ["available": false], "openai": ["available": false]]
        case (false, "speech"):
            // No Mac to speak, so this device's own voice reads instead.
            throw cannot
        case (true, "next-message"):
            return ["text": DemoFixtures.nextMessages[call.profile] ?? NSNull()] as [String: Any]
        case (_, "next-message/settings"):
            return ["model": call.fields["model"] ?? NSNull(),
                    "models": [["id": "northwind/northwind-fast", "name": "northwind-fast", "provider": "northwind"]]] as [String: Any]
        case (true, "recap"):
            return ["text": DemoFixtures.profile(call.profile).recap, "at": now - 1_800] as [String: Any]
        case (true, "access/devices"), (false, "access/revoke"), (false, "access/settings"), (false, "access/computer"), (false, "access/mail"):
            // Two made-up devices, so the screen has something to show. A demo holds no keys to give or take.
            return ["only": false, "sharedSince": now - 9 * 86_400, "computerApproving": true, "mailApproving": true, "devices": [
                ["id": "demo-phone", "name": "Alex's iPhone", "made": now - 40 * 86_400, "seen": now - 60, "this": true, "computer": true, "mail": true],
                ["id": "demo-pad", "name": "Alex's iPad", "made": now - 12 * 86_400, "seen": now - 3 * 86_400, "this": false, "computer": false, "mail": true],
            ]] as [String: Any]
        case (_, "watching"):
            return DemoFixtures.watching(call.fields["sources"] as? [String: Bool] ?? [:])
        case (true, "overview"), (false, "overview/settings"), (false, "overview/refresh"):
            // The inbox's own summary, switched on and already written.
            return ["on": true, "bots": DemoData.bots.map(\.profile), "waiting": true,
                    "text": "Three things are waiting on you: the Contoso reply to Priya, DevOps's OK to roll back checkout, and Family's question about Friday's airport transfer. Research Lead picked Contoso on price and is still gathering regional discounts. Product finished the 4.2 release notes, and Marketing is holding the launch email until they're final.",
                    "at": now - 900, "running": false, "problem": NSNull(),
                    "choices": DemoData.bots.map { ["profile": $0.profile, "name": $0.name] }] as [String: Any]
        case (true, "links"):
            return ["rules": [["pattern": #"\bNW-\d+\b"#, "url": "https://tracker.example.com/issue/$0"]]]
        case (true, "mail/accounts"):
            return ["accounts": [["email": "alex@example.com", "default": true], ["email": "alex.rivera@example.com", "default": false]]]
        case (true, "calendar/accounts"):
            return ["accounts": ["alex@example.com", "alex.rivera@example.com"]]
        case (false, "mail/send"):
            return ["id": "demo-mail-\(memory.next())"]
        case (false, "calendar/invite"):
            return ["id": "demo-event-\(memory.next())", "guests": (call.fields["guests"] as? [Any])?.count ?? 0] as [String: Any]
        case (true, "search"):
            return ["hits": search(call.query["q"] ?? "", now: now)]
        case (true, "achievements"):
            return DemoFixtures.achievements(now: now)
        case (true, "models/configured"):
            return ["models": DemoFixtures.models.flatMap { provider in provider.models.map { ["provider": provider.provider, "model": $0] } }]
        case (false, "models/default"):
            let model = call.text("model") ?? memory.defaultModel.model, provider = call.text("provider") ?? memory.defaultModel.provider
            memory.defaultModel = (model, provider)
            if call.fields["all"] as? Bool == true {
                for profile in DemoFixtures.profiles.map(\.id) { memory.overrides[profile, default: [:]].merge(["model": model, "provider": provider]) { $1 } }
            }
            return nil
        case (true, "groups"):
            return ["groups": [Any]()]
        case (false, "groups"):
            throw cannot
        case (false, "pair/new"):
            return ["bots": [Any](), "unready": [Any]()]
        case (false, "inbox/state"):
            let answered = memory.answered, closed = memory.closedCards
            return ["items": DemoData.inbox.values.map { state in
                var state = state
                if answered.contains(state.session) { state.needs.removeAll { $0.kind == "approval" } }
                state.needs.removeAll { $0.card.map(closed.contains) == true }
                return inboxRow(state)
            }]
        case (false, "inbox/close"):
            if let card = call.text("card") { memory.closedCards.insert(card) }
            return nil
        case (false, "private-check"):
            return ["private": false]
        case (true, "calls"):
            return ["calls": [Any]()]
        case (true, "faces"):
            // Faces are drawn on the Mac, so the demo has none to offer.
            return ["seed": "demo", "faces": [Any]()] as [String: Any]
        case (true, "controls"):
            return controls(call, &memory)
        case (false, "controls/respond"):
            if let session = call.text("session") { memory.answered.insert(session) }
            return nil
        case (false, "controls/correct"):
            return ["status": "queued"]
        case (false, "controls/session"):
            return sessionControl(call, memory)
        case (true, "files"):
            guard let data = DemoFixtures.document(named: (call.query["path"] ?? "").split(separator: "/").last.map(String.init) ?? "") else {
                throw APIError(status: 404, message: "This is a demo, so there's no Mac to fetch the file from.")
            }
            return data
        case (false, "uploads"):
            return ["path": "/demo/uploads/\(call.query["name"] ?? "file")"]
        default:
            return nil
        }
    }

    // MARK: One bot

    private static func bot(_ profile: String, _ rest: [String], _ call: Call, _ memory: inout Memory) throws -> Any? {
        let get = call.method == "GET"
        let now = Date().timeIntervalSince1970
        let base = DemoFixtures.profile(profile)
        switch (get, rest.joined(separator: "/")) {
        case (true, ""):
            let files = memory.files(profile), model = memory.model(profile), changed = memory.overrides[profile] ?? [:]
            return ["title": memory.title(profile), "description": changed["description"] as? String ?? base.about,
                    "model": model.model, "provider": model.provider, "standalone": false, "platforms": base.platforms,
                    "toolsets": base.toolsets, "skills": files.filter { $0.path.hasPrefix("skills/") }.count,
                    "personality": files.first { $0.path == "SOUL.md" }?.content ?? "",
                    "stats": ["sessions": base.chats, "messages": base.messages, "tokens": base.tokens, "cost": base.cost,
                              "sources": Dictionary(uniqueKeysWithValues: (["api_server"] + base.platforms).enumerated().map { ($1, base.chats / (2 << $0)) })] as [String: Any]]
        case (false, ""):
            // Name, description, the hide flag and the two voice switches all arrive here.
            let kept = call.fields.filter { ["title", "description", "hidden", "voiceCalls", "voiceContext", "nextMessage"].contains($0.key) }
            memory.overrides[profile, default: [:]].merge(kept) { $1 }
            return nil
        case (false, "model"):
            memory.overrides[profile, default: [:]].merge(call.fields.filter { ["model", "provider"].contains($0.key) }) { $1 }
            return nil
        case (true, "jobs"):
            return ["jobs": DemoFixtures.helperJobs(for: profile, now: now, detail: false)]
        case (true, "growth"):
            let skills = base.skills
            let events = skills.enumerated().map { index, skill -> [String: Any] in
                ["kind": index == 0 ? "improved" : index == 1 ? "learned" : "improved", "name": skill.name,
                 "at": now - Double(index * 4 + 2) * 86_400]
            }
            let notes = memory.files(profile).first { $0.path == "memories/MEMORY.md" }?.content ?? ""
            return ["events": events, "top_skills": skills.sorted { $0.uses > $1.uses }.map { ["name": $0.name, "uses": $0.uses] as [String: Any] },
                    "memory": ["percent": notes.count * 100 / DemoFixtures.limits.memory, "entries": entries(notes).count]]
        case (true, "memory"):
            let files = memory.files(profile)
            func notebook(_ path: String, _ limit: Int) -> [String: Any] {
                let content = files.first { $0.path == path }?.content ?? ""
                return ["entries": entries(content), "chars": content.count, "limit": limit]
            }
            return ["memory": notebook("memories/MEMORY.md", DemoFixtures.limits.memory),
                    "user": notebook("memories/USER.md", DemoFixtures.limits.user)]
        case (true, "files"):
            return ["files": memory.files(profile).map(fileRow)]
        case (true, "file"):
            let path = call.query["path"] ?? ""
            guard let file = memory.files(profile).first(where: { $0.path == path }) else {
                throw APIError(status: 404, message: "That skill no longer exists.")
            }
            return ["path": file.path, "content": file.content, "version": "demo-\(file.version)", "limit": orNull(limit(file.path)),
                    "sharedWith": [Any]()] as [String: Any]
        case (false, "file"):
            guard let path = call.text("path"), let content = call.text("content") else { throw missing }
            var files = memory.files(profile)
            if let index = files.firstIndex(where: { $0.path == path }) {
                files[index].content = content
                files[index].version += 1
            } else {
                files.append(File(path: path, content: content))
            }
            memory.files[profile] = files
            return ["version": "demo-\(files.first { $0.path == path }?.version ?? 1)"]
        case (true, "bar"):
            return bar(profile, memory, now: now)
        case (false, "bar"):
            var changed = memory.bars[profile] ?? Bar()
            if let show = call.fields["show"] as? Bool { changed.show = show }
            for (name, value) in call.fields["sources"] as? [String: Bool] ?? [:] where changed.sources[name] != nil { changed.sources[name] = value }
            if let order = call.fields["order"] as? [String] { changed.order = order }
            if let hidden = call.fields["hidden"] as? [String] { changed.hidden = Set(hidden) }
            if call.fields["feed"] is NSNull { changed.feedRemoved = true }
            if let every = (call.fields["feed"] as? [String: Any])?["every"] as? Int { changed.every = every }
            memory.bars[profile] = changed
            return bar(profile, memory, now: now)
        case (true, "apps"):
            return ["apps": DemoFixtures.apps(for: profile)]
        default:
            break
        }
        if rest.first == "jobs", rest.count == 2 {
            return ["jobs": DemoFixtures.helperJobs(for: profile, now: now, detail: true).filter { $0["id"] as? String == rest[1] }]
        }
        if rest.first == "apps", rest.count == 3, rest[2] == "open", !get,
           let app = DemoFixtures.apps(for: profile).first(where: { $0["name"] as? String == rest[1] }) {
            return ["path": "/demo/\(profile)/\(rest[1])/index.html", "title": app["title"] ?? ""] as [String: Any]
        }
        return nil
    }

    private static func orNull(_ value: Any?) -> Any { value ?? NSNull() }

    private static func entries(_ content: String) -> [String] {
        BotFileReading(path: "memories/", content: content).sections
    }

    private static func limit(_ path: String) -> Int? {
        ["memories/MEMORY.md": DemoFixtures.limits.memory, "memories/USER.md": DemoFixtures.limits.user][path]
    }

    private static func skillName(_ file: File) -> String {
        file.path.split(separator: "/").dropLast().last.map(String.init) ?? file.path
    }

    private static func fileRow(_ file: File) -> [String: Any] {
        switch file.path {
        case "SOUL.md":
            return ["path": file.path, "title": "Soul", "group": "soul", "chars": file.content.count, "limit": NSNull()]
        case "memories/MEMORY.md", "memories/USER.md":
            return ["path": file.path, "title": file.path.hasSuffix("USER.md") ? "About you" : "About its work", "group": "memory",
                    "chars": file.content.count, "limit": orNull(limit(file.path))]
        default:
            return ["path": file.path, "title": skillName(file), "group": "skill",
                    "subtitle": BotFileReading(path: file.path, content: file.content).description ?? ""]
        }
    }

    private static func bar(_ profile: String, _ memory: Memory, now: Double) -> [String: Any] {
        let settings = memory.bars[profile] ?? Bar()
        let all = DemoFixtures.barValues(for: profile).filter { !(settings.feedRemoved && $0["source"] as? String == "feed") }
        func key(_ value: [String: Any]) -> String { value["key"] as? String ?? "" }
        let first = settings.order.compactMap { name in all.first { key($0) == name } }
        let values = (first + all.filter { !settings.order.contains(key($0)) }).map { $0.merging(["hidden": settings.hidden.contains(key($0))]) { $1 } }
        let shown = values.filter { $0["hidden"] as? Bool == false && settings.sources[$0["source"] as? String ?? ""] == true }
        var result: [String: Any] = ["show": settings.show, "sources": settings.sources, "values": values]
        if let host = DemoFixtures.barFeed(for: profile), !settings.feedRemoved {
            result["feed"] = ["host": host, "every": settings.every, "at": now - 540] as [String: Any]
        }
        if settings.show, !shown.isEmpty { result["text"] = shown.compactMap { $0["text"] as? String }.joined(separator: " · ") }
        return result
    }

    // MARK: Routines and conversations

    private static func job(_ routine: Routine) -> [String: Any] {
        let stamp = ISO8601DateFormatter()
        var row: [String: Any] = ["id": routine.id, "name": routine.name, "prompt": routine.prompt, "schedule_display": routine.cron,
                                  "schedule": ["kind": "cron", "expr": routine.cron, "display": routine.cron],
                                  "enabled": !routine.paused, "state": routine.paused ? "paused" : "scheduled", "last_status": "ok", "deliver": routine.deliver,
                                  "last_run_at": stamp.string(from: routine.lastRun)]
        if !routine.paused, let next = nextRun(routine.cron, after: Date()) { row["next_run_at"] = stamp.string(from: next) }
        return row
    }

    /// When a routine would next run, for the shapes the app's own pickers make.
    static func nextRun(_ cron: String, after now: Date, calendar: Calendar = .current) -> Date? {
        func next(_ hour: Int, _ minute: Int, where fits: (Date) -> Bool) -> Date? {
            for offset in 0..<62 {
                guard let day = calendar.date(byAdding: .day, value: offset, to: now),
                      let time = calendar.date(bySettingHour: hour, minute: minute, second: 0, of: day), time > now, fits(time) else { continue }
                return time
            }
            return nil
        }
        switch RoutineSchedule.parse(cron) {
        case .minutes(let count):
            return now.addingTimeInterval(Double(count) * 60)
        case .hours:
            return calendar.nextDate(after: now, matching: DateComponents(minute: 0, second: 0), matchingPolicy: .nextTime)
        case .daily(let hour, let minute):
            return next(hour, minute) { _ in true }
        case .weekdays(let hour, let minute):
            return next(hour, minute) { (2...6).contains(calendar.component(.weekday, from: $0)) }
        case .weekly(let days, let hour, let minute):
            return next(hour, minute) { days.contains(calendar.component(.weekday, from: $0) - 1) }
        case .monthly(let day, let hour, let minute):
            return next(hour, minute) { calendar.component(.day, from: $0) == day }
        case .custom:
            return nil
        }
    }

    private static func botChat(_ profile: String, _ memory: Memory) -> [String: Any] {
        let base = DemoFixtures.profile(profile), now = Date().timeIntervalSince1970
        return ["id": "demo-\(profile)", "source": "bot_peer_dm", "title": "Bot Chat", "preview": base.about,
                "message_count": base.messages, "last_active": now - 600, "started_at": now - 96 * 86_400]
    }

    /// Earlier conversations, which carry the bot's usage between them.
    private static func pastSessions(_ profile: String) -> [[String: Any]] {
        let base = DemoFixtures.profile(profile), now = Date().timeIntervalSince1970
        let share = max(base.past.count, 1)
        return base.past.enumerated().map { index, past in
            ["id": "demo-\(profile)-past-\(index + 1)", "source": past.source, "title": past.title, "preview": past.turns.first ?? "",
             "message_count": past.turns.count, "last_active": now - past.daysAgo * 86_400, "started_at": now - past.daysAgo * 86_400 - 900,
             "input_tokens": base.tokens * 4 / 5 / share, "output_tokens": base.tokens / 5 / share,
             "estimated_cost_usd": base.cost / Double(share)]
        }
    }

    private static func pastMessages(_ profile: String, session: String) -> [[String: Any]]? {
        let base = DemoFixtures.profile(profile), now = Date().timeIntervalSince1970
        guard let index = base.past.indices.first(where: { "demo-\(profile)-past-\($0 + 1)" == session }) else { return nil }
        let past = base.past[index]
        return past.turns.enumerated().map { turn, text in
            ["id": "\(session)-\(turn + 1)", "role": turn.isMultiple(of: 2) ? "user" : "assistant", "content": text,
             "timestamp": now - past.daysAgo * 86_400 - 900 + Double(turn * 40)]
        }
    }

    /// Finds the words in every bot's earlier messages, with the match marked the way the bridge marks it.
    private static func search(_ text: String, now: Double) -> [[String: Any]] {
        let wanted = text.trimmingCharacters(in: .whitespaces)
        guard wanted.count >= 2 else { return [] }
        var hits: [[String: Any]] = []
        for base in DemoFixtures.profiles {
            for past in base.past {
                for (turn, line) in past.turns.enumerated() {
                    guard let match = line.range(of: wanted, options: .caseInsensitive) else { continue }
                    let snippet = line.replacingCharacters(in: match, with: "\u{27e6}\(line[match])\u{27e7}")
                    hits.append(["profile": base.id, "session": "demo-\(base.id)", "id": "demo-\(base.id)-found-\(hits.count + 1)",
                                 "role": turn.isMultiple(of: 2) ? "user" : "assistant",
                                 "at": now - past.daysAgo * 86_400 + Double(turn * 40), "snippet": snippet])
                }
            }
        }
        return Array(hits.sorted { ($0["at"] as? Double ?? 0) > ($1["at"] as? Double ?? 0) }.prefix(20))
    }

    private static func inboxRow(_ state: InboxState) -> [String: Any] {
        var row: [String: Any] = ["session": state.session, "unread": state.unread, "working": state.working,
                                  "needs": state.needs.map { need -> [String: Any] in
                                      var entry: [String: Any] = ["kind": need.kind, "title": need.title]
                                      entry["card"] = need.card
                                      entry["due"] = need.due
                                      entry["prompt"] = need.prompt
                                      entry["generation"] = need.generation
                                      return entry
                                  }]
        row["upcoming"] = (state.upcoming ?? []).map { need -> [String: Any] in
            var entry: [String: Any] = ["kind": need.kind, "title": need.title]
            entry["card"] = need.card
            entry["due"] = need.due
            return entry
        }
        row["tool"] = state.tool
        row["detail"] = state.detail
        return row
    }

    // MARK: Chat controls

    private static func controls(_ call: Call, _ memory: inout Memory) -> [String: Any] {
        let profile = call.profile, session = call.query["session"] ?? ""
        var pending: [[String: Any]] = []
        if !memory.answered.contains(session), let bot = DemoData.bots.first(where: { $0.sessionId == session }),
           let control = DemoData.control(for: bot) {
            var row: [String: Any] = ["kind": control.kind, "prompt_id": control.promptId, "execution_generation": control.executionGeneration,
                                      "choices": control.choices, "multi_select": control.multiSelect]
            row["command"] = control.command
            row["description"] = control.description
            row["question"] = control.question
            if !control.jobs.isEmpty { row["jobs"] = control.jobs.map { ["index": $0.index, "name": $0.name, "summary": $0.summary] as [String: Any] } }
            pending = [row]
        }
        let apps = DemoFixtures.apps(for: profile)
        var result: [String: Any] = ["running": false, "generation": 1, "pending": pending, "choosesJobs": true,
                                     "context": ["percent": DemoFixtures.profile(profile).context],
                                     "model": memory.model(profile).model, "apps": apps]
        if let text = bar(profile, memory, now: Date().timeIntervalSince1970)["text"] as? String {
            var status: [String: Any] = ["text": text]
            status["app"] = apps.first?["name"]
            result["status"] = status
        }
        return result
    }

    /// Hermes's own controls for one chat: its commands, thinking effort, context and helpers.
    private static func sessionControl(_ call: Call, _ memory: Memory) -> [String: Any] {
        let base = DemoFixtures.profile(call.profile)
        switch call.text("action") {
        case "commands":
            return ["commands": DemoFixtures.commands.map { ["name": $0.0, "description": $0.1] }]
        case "slash":
            let command = call.text("command") ?? ""
            if command.hasPrefix("/usage") {
                return ["output": "\(base.messages.formatted()) messages and \(base.tokens.formatted(.number.notation(.compactName))) tokens so far, on \(memory.model(call.profile).model)."]
            }
            if command.hasPrefix("/skills") {
                return ["output": base.skills.map { "\($0.name): \($0.about)" }.joined(separator: "\n")]
            }
            return ["output": "Done."]
        case "context":
            let size = 200_000, used = size * base.context / 100
            return ["max": size, "percent": base.context,
                    "categories": [["label": "Conversation", "tokens": used * 6 / 10], ["label": "Tools and skills", "tokens": used * 3 / 10],
                                   ["label": "Memory", "tokens": used / 10]]]
        case "helpers":
            return ["helpers": [Any]()]
        case "stop_helper":
            return ["found": false]
        case "reasoning":
            var result: [String: Any] = ["ok": true]
            result["effort"] = call.text("effort")
            return result
        default:
            return ["ok": true]
        }
    }

    // MARK: Connectors

    private static func connectors(_ call: Call, _ memory: inout Memory) throws -> Any? {
        let profile = call.profile
        var list = memory.connectors(profile)
        let name = (call.text("name") ?? call.query["name"] ?? "").lowercased()
        switch (call.method, call.route) {
        case ("GET", "connectors"):
            return ["connectors": list]
        case ("GET", "connectors/sites"):
            let profiles = ["default", "product", "devops", "research", "marketing"]
            return ["sites": Dictionary(uniqueKeysWithValues: profiles.map { profile in
                (profile, Dictionary(uniqueKeysWithValues: memory.connectors(profile).compactMap { entry -> (String, String)? in
                    guard let name = entry["name"] as? String, let site = ConnectorSites.site(ofURL: entry["url"] as? String) else { return nil }
                    return (ConnectorSites.key(name), site)
                }))
            })]
        case ("GET", "connectors/catalog"):
            let installed = Set(list.compactMap { $0["name"] as? String })
            return ["catalog": DemoFixtures.catalog.map { entry -> [String: Any] in
                ["name": entry.name, "description": entry.about, "installed": installed.contains(entry.name), "url": entry.url,
                 "requires": [String]()]
            }]
        case ("POST", "connectors/add"):
            guard !name.isEmpty, !list.contains(where: { $0["name"] as? String == name }) else { return nil }
            if let known = DemoFixtures.catalog.first(where: { $0.name == name }) {
                list.append(DemoFixtures.connector(known.name, url: known.url, tools: known.tools))
            } else {
                list.append(DemoFixtures.connector(name, url: call.text("url") ?? "", tools: 5, auth: call.text("auth") ?? "none"))
            }
            memory.connectors[profile] = list
            return nil
        case ("POST", "connectors/remove"):
            memory.connectors[profile] = list.filter { $0["name"] as? String != name }
            return nil
        case ("POST", "connectors/test"):
            return ["ok": list.contains { $0["name"] as? String == name }]
        case ("POST", "connectors/signin"):
            // Signing in means the service's own page and a real account, which a demo has neither of.
            throw cannot
        case ("GET", "connectors/poll"):
            return ["status": "approved"]
        default:
            return nil
        }
    }

    // MARK: Tidings

    private static func tidings(_ call: Call, _ memory: inout Memory) -> Any? {
        let now = Date()
        switch (call.method, call.route) {
        case ("GET", "tidings"):
            break
        case ("POST", "tidings/settings"):
            for (name, value) in call.fields where name == "model" || DemoFixtures.tidingsDefaults()[name] != nil {
                memory.tidings[name] = value is NSNull ? nil : value
            }
            if let sender = call.text("unmute") {
                memory.tidings["muted"] = (memory.tidings["muted"] as? [String] ?? []).filter { $0 != sender }
            }
        case ("POST", "tidings/refresh"):
            // A look takes a few seconds, like the real one, and then turns up something new.
            if memory.lookingUntil == nil { memory.lookingUntil = now.addingTimeInterval(4) }
        case ("POST", "tidings/rate"):
            if let id = call.text("id") {
                var rating: [String: Any] = [:]
                rating["rating"] = call.text("rating")
                rating["note"] = call.text("note")
                memory.ratings[id] = rating
            }
        case ("POST", "tidings/close"):
            if let id = call.text("id") { memory.closed.insert(id) }
            memory.closed.formUnion(call.fields["ids"] as? [String] ?? [])
        case ("POST", "tidings/mute"):
            guard let id = call.text("id"),
                  let card = DemoFixtures.tidingsCards(now: now.timeIntervalSince1970, afterLooking: true).first(where: { $0["id"] as? String == id }),
                  let sender = (card["mail"] as? [String: Any])?["sender"] as? String else { return nil }
            memory.closed.insert(id)
            memory.tidings["muted"] = [sender] + (memory.tidings["muted"] as? [String] ?? [])
        case ("POST", "tidings/context"):
            return nil
        default:
            return nil
        }
        if let until = memory.lookingUntil, until <= now {
            memory.lookingUntil = nil
            memory.ran = until
            memory.looked = true
        }
        var feed = memory.tidings
        let fallback = memory.defaultModel
        feed["defaultModel"] = ["provider": fallback.provider, "model": fallback.model]
        feed["running"] = memory.lookingUntil != nil
        feed["ran"] = memory.ran.timeIntervalSince1970
        let kinds = feed["kinds"] as? [String] ?? [], allowed = feed["allowed"] as? [String] ?? []
        let names = Dictionary(DemoFixtures.profiles.map { ($0.title, $0.id) }) { first, _ in first }
        let cards = DemoFixtures.tidingsCards(now: now.timeIntervalSince1970, afterLooking: memory.looked).filter { card in
            guard feed["on"] as? Bool == true, let id = card["id"] as? String, !memory.closed.contains(id),
                  kinds.contains(card["kind"] as? String ?? "") else { return false }
            // A card only exists if Tidings may read at least one of the chats it came from.
            return (card["from"] as? [String] ?? []).contains { allowed.contains(names[$0] ?? "") }
        }
        feed["cards"] = cards.map { card in
            card.merging(memory.ratings[card["id"] as? String ?? ""] ?? [:]) { $1 }
        }
        return feed
    }
}

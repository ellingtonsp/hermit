import Foundation
import Network
import SwiftUI
import XCTest
@testable import Hermit

/// A stand-in for a Mac running Hermes and the bridge, on a port of this device's own.
final class FakeMac: @unchecked Sendable {
    struct Request: Sendable { let path: String, key: String, body: Data, once: String }

    private let lock = NSLock()
    private let listener: NWListener
    private var seen: [Request] = []
    private var held: [String: Bool] = [:]
    private var good: Set<String>
    private var profiles: [String]
    private var reachable = true
    private var refused: Set<String> = []
    private var onlyOwnKeys = false, newKeyWorks = true
    private var controls: [String: Any] = [:]
    private var refusal: [String: String]?
    private var holding: String?
    private var late: [@Sendable () -> Void] = []
    private var fixed: [String: [String: Any]] = [:]
    private var silent: String?
    private var refusedPaths: Set<String> = []
    private var oddly: [String: (Int, [String: Any])] = [:]
    private(set) var port: UInt16 = 0

    init(keys: Set<String>, profiles: [String]) async throws {
        good = keys
        self.profiles = profiles
        let options = NWParameters.tcp
        options.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        listener = try NWListener(using: options)
        listener.newConnectionHandler = { [weak self] connection in
            connection.start(queue: .global())
            self?.read(connection, so: Data())
        }
        await withCheckedContinuation { (ready: CheckedContinuation<Void, Never>) in
            listener.stateUpdateHandler = { if case .ready = $0 { ready.resume() } }
            listener.start(queue: .global())
        }
        listener.stateUpdateHandler = nil
        port = listener.port?.rawValue ?? 0
    }

    var address: String { "http://127.0.0.1:\(port)" }
    var origin: String { ServerAddress.origin(URL(string: address)!) }
    var requests: [Request] { lock.withLock { seen } }
    var switches: [String: Bool] { lock.withLock { held } }
    func forget() { lock.withLock { seen = [] } }
    func set(reachable now: Bool) { lock.withLock { reachable = now } }
    func set(_ name: String, _ value: Bool) { lock.withLock { held[name] = value } }
    func refuse(_ names: Set<String>) { lock.withLock { refused = names } }
    func drop(key: String) { lock.withLock { _ = good.remove(key) } }
    func takeOnlyOwnKeys() { lock.withLock { onlyOwnKeys = true } }
    func handOutKeysThatFail() { lock.withLock { newKeyWorks = false } }
    /// What `/controls` reports, as JSON.
    func wait(on json: String) { lock.withLock { controls = (try? JSONSerialization.jsonObject(with: Data(json.utf8))) as? [String: Any] ?? [:] } }
    func refuseAnswers(_ message: String?, code: String? = nil) {
        lock.withLock { refusal = message.map { ["message": $0].merging(code.map { ["code": $0] } ?? [:]) { $1 } } }
    }
    /// Keeps requests to paths ending so waiting, until `letGo`.
    func hold(_ path: String) { lock.withLock { holding = path } }
    var heldCount: Int { lock.withLock { late.count } }
    func letGo() {
        let waiting = lock.withLock { defer { holding = nil; late = [] }; return late }
        waiting.forEach { $0() }
    }
    /// Answers only one of those waiting, counted from the oldest.
    func letGo(_ index: Int) { lock.withLock { late.remove(at: index) }() }
    /// What was sent to paths ending so, oldest first.
    func sent(_ path: String) -> [[String: Any]] {
        requests.filter { $0.path.hasSuffix(path) }.compactMap { (try? JSONSerialization.jsonObject(with: $0.body)) as? [String: Any] }
    }
    /// What to answer at a path, for what this stand-in doesn't know.
    func give(_ path: String, _ answer: [String: Any]) { lock.withLock { fixed[path] = answer } }
    /// What another program at the same address answers, or nil to go back.
    func answerOddly(_ path: String, _ status: Int?, _ answer: [String: Any] = [:]) { lock.withLock { oddly[path] = status.map { ($0, answer) } } }
    /// Takes requests under `path` and never answers them.
    func goSilent(on path: String = "/") { lock.withLock { silent = path } }
    func refusePath(_ path: String, _ on: Bool) { lock.withLock { if on { refusedPaths.insert(path) } else { refusedPaths.remove(path) } } }
    func stop() { listener.cancel() }

    private func read(_ connection: NWConnection, so far: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 1 << 20) { [weak self] data, _, done, error in
            guard let self, error == nil else { return connection.cancel() }
            let all = far + (data ?? Data())
            guard let end = all.range(of: Data("\r\n\r\n".utf8)) else {
                return done ? connection.cancel() : self.read(connection, so: all)
            }
            let lines = String(decoding: all[..<end.lowerBound], as: UTF8.self).components(separatedBy: "\r\n")
            func header(_ name: String) -> String {
                lines.first { $0.lowercased().hasPrefix(name + ":") }.map { $0.dropFirst(name.count + 1).trimmingCharacters(in: .whitespaces) } ?? ""
            }
            let body = Data(all[end.upperBound...])
            guard body.count >= Int(header("content-length")) ?? 0 else { return self.read(connection, so: all) }
            let path = lines[0].split(separator: " ").dropFirst().first.map(String.init) ?? "/"
            let request = Request(path: path, key: header("authorization").replacingOccurrences(of: "Bearer ", with: ""), body: body, once: header("idempotency-key"))
            if let quiet = self.lock.withLock({ self.silent }), request.path.hasPrefix(quiet) { return }
            let reply: @Sendable () -> Void = {
                let (status, answer) = self.answer(request)
                let text = (try? JSONSerialization.data(withJSONObject: answer)) ?? Data("{}".utf8)
                let head = "HTTP/1.1 \(status) X\r\nContent-Type: application/json\r\nContent-Length: \(text.count)\r\nConnection: close\r\n\r\n"
                connection.send(content: Data(head.utf8) + text, completion: .contentProcessed { _ in connection.cancel() })
            }
            let isHeld = self.lock.withLock {
                guard let path = self.holding, request.path.hasSuffix(path) else { return false }
                self.late.append(reply)
                return true
            }
            if !isHeld { reply() }
        }
    }

    private func answer(_ request: Request) -> (Int, [String: Any]) {
        lock.withLock {
            seen.append(request)
            guard reachable else { return (503, [:]) }
            if onlyOwnKeys, !request.key.hasPrefix("hd_") {
                return request.path.hasPrefix("/app/")
                    ? (401, ["error": ["code": "own_key_needed", "message": "Pair this one again."]]) : (200, [:])
            }
            guard good.contains(request.key) else { return (401, ["error": "unauthorized"]) }
            let path = request.path.split(separator: "?").first.map(String.init) ?? request.path
            let fields = (try? JSONSerialization.jsonObject(with: request.body)) as? [String: Any] ?? [:]
            if refusedPaths.contains(path) { return (401, ["error": "unauthorized"]) }
            if let odd = oddly[path] { return odd }
            if let answer = fixed[path] { return (200, answer) }
            switch path {
            case "/app/bots": return (200, ["bots": profiles.map { ["profile": $0] }])
            case "/app/pair/new":
                let have = fields["have"] as? [String] ?? []
                return (200, ["bots": profiles.filter { !have.contains($0) }.map { ["profile": $0, "key": "key-\($0)"] }, "unready": []])
            case "/app/access/devices", "/app/access/revoke": return (200, ["only": false, "devices": []])
            case "/app/access/enroll":
                if newKeyWorks { good.insert("hd_new") }
                return (200, ["device": "new1", "token": "hd_new", "bots": profiles.map { ["profile": $0] }])
            case "/app/integrations":
                let changed = fields["changed"] as? [String] ?? []
                if changed.contains(where: { refused.contains($0) && fields[$0] as? Bool == true }) {
                    return (403, ["error": ["message": "Allow this device on your Mac first."]])
                }
                for name in changed { held[name] = fields[name] as? Bool }
                return (200, held)
            case "/app/controls": return (200, controls)
            case "/app/controls/respond":
                return refusal.map { (409, ["error": $0]) } ?? (200, ["status": "resolved"])
            default:
                if path.contains("/api/jobs") { return (200, [:]) }
                return path.hasSuffix("/v1/capabilities") ? (200, [:]) : (404, ["error": "not found"])
            }
        }
    }
}

/// Pairing, removing a bot, disconnecting and the Mac's switches, against a stand-in Mac. The store saves to the
/// app's own settings, so these run one at a time and leave them as an unpaired app has them.
@MainActor
final class PairedMacTests: XCTestCase {
    private var macs: [FakeMac] = []
    /// XCTest tears down after a skipped setup too, and that must never disconnect a real pairing.
    private var mayDisconnect = false

    override func setUp() async throws {
        try await super.setUp()
        try XCTSkipIf(!AppStore().bots.isEmpty, "Paired with a real Mac")
        mayDisconnect = true
    }

    override func tearDown() async throws {
        guard mayDisconnect else { return try await super.tearDown() }
        for name in [Integrations.notes, Integrations.terminal, Integrations.macCalls] { UserDefaults.standard.removeObject(forKey: name) }
        AppStore().disconnect()
        try await Task.sleep(for: .milliseconds(200))
        macs.forEach { $0.stop() }
        macs = []
        try await super.tearDown()
    }

    func mac(keys: Set<String>, profiles: [String] = ["default", "family"]) async throws -> FakeMac {
        let mac = try await FakeMac(keys: keys, profiles: profiles)
        macs.append(mac)
        return mac
    }

    private func pair(_ store: AppStore, _ mac: FakeMac, keys: [String: String]) async throws {
        let bots = keys.keys.sorted().map { PairingCode.Entry(profile: $0, key: keys[$0]) }
        try await store.pair(PairingCode(url: mac.address, bots: bots), approvedHTTPOrigin: mac.origin)
    }

    func pair(_ store: AppStore, _ mac: FakeMac, device: String) async throws {
        try await store.pair(PairingCode(url: mac.address, bots: [.init(profile: "default"), .init(profile: "family")], token: device, device: "d1"),
                             approvedHTTPOrigin: mac.origin)
    }

    private func plugin(_ more: [String: Any] = [:]) -> [String: Any] {
        ["installed": "0.75.72", "latest": "0.75.73", "available": true, "canUpdate": true].merging(more) { $1 }
    }

    func testAnUpdateIsFollowedFromWaitingToDone() async throws {
        let mac = try await mac(keys: ["hd_one"]), store = AppStore()
        try await pair(store, mac, device: "hd_one")
        mac.give("/app/updates/bridge", plugin(["waits": true, "request": NSNull()]))
        await store.refreshPluginUpdate(now: true)
        XCTAssertNil(store.pluginProgress)
        let waiting = plugin(["waits": true, "request": ["stage": "waiting", "bots": [["profile": "family", "name": "Family"]], "holding": "a bot is working"]])
        // A look that began before the tap, and is answered after it, doesn't hide that it's waiting.
        mac.hold("/updates/bridge")
        let early = Task { await store.refreshPluginUpdate(now: true) }
        try await until("the early look arrived") { mac.heldCount == 1 }
        let tap = Task { await store.installPluginUpdate() }
        try await until("the tap arrived") { mac.heldCount == 2 }
        mac.give("/app/updates/bridge", waiting)
        mac.letGo(1)
        await tap.value
        mac.give("/app/updates/bridge", plugin(["waits": true, "request": NSNull()]))
        mac.letGo(0)
        await early.value
        XCTAssertEqual(store.pluginUpdate?.request?.waiting, true)
        XCTAssertFalse(store.pluginUpdating)
        XCTAssertEqual(store.pluginProgress, "Waiting for Family to finish. Then your bots are away for a minute or two.")
        mac.give("/app/updates/bridge", plugin(["waits": true, "request": ["stage": "restarting"]]))
        mac.letGo()
        try await until("it followed the update by itself") { store.pluginUpdate?.request?.stage == "restarting" }
        mac.set(reachable: false)
        try await until("it noticed the bridge was away") { store.pluginLost != nil }
        XCTAssertEqual(store.pluginProgress, "Updating. Your bots are away for a minute or two.")
        mac.set(reachable: true)
        mac.give("/app/updates/bridge", ["installed": "0.75.73", "latest": "0.75.73", "available": false, "canUpdate": true, "waits": true,
                                         "request": ["stage": "done", "since": Date.now.timeIntervalSince1970]])
        await store.refreshPluginUpdate(now: true)
        XCTAssertEqual(store.pluginProgress, "Updated")
        XCTAssertNil(store.pluginLost)
    }

    func testAWaitThatCantBeSeenIsntShownAsWaiting() async throws {
        let mac = try await mac(keys: ["hd_one"]), store = AppStore()
        try await pair(store, mac, device: "hd_one")
        mac.give("/app/updates/bridge", plugin(["waits": true, "request": ["stage": "waiting"]]))
        await store.refreshPluginUpdate(now: true)
        mac.set(reachable: false)
        await store.refreshPluginUpdate(now: true)
        XCTAssertEqual(store.pluginProgress?.hasPrefix("Hermit can't see how the update is going."), true)
    }

    func testARefusedUpdateSaysWhyAndCancelGoesToItsOwnPlace() async throws {
        let mac = try await mac(keys: ["hd_one"]), store = AppStore()
        try await pair(store, mac, device: "hd_one")
        mac.give("/app/updates/bridge", plugin(["waits": true]))
        await store.refreshPluginUpdate(now: true)
        mac.answerOddly("/app/updates/bridge", 403, ["error": ["message": "This device doesn't have Computer on yet."]])
        await store.installPluginUpdate()
        XCTAssertEqual(store.pluginProblem, "This device doesn't have Computer on yet.")
        XCTAssertNil(store.pluginProgress)
        mac.answerOddly("/app/updates/bridge", nil)
        mac.give("/app/updates/bridge/cancel", ["ok": true, "request": ["stage": "cancelled", "since": Date.now.timeIntervalSince1970]])
        await store.installPluginUpdate(cancel: true)
        XCTAssertNil(store.pluginProblem)
        XCTAssertEqual(store.pluginProgress, "The update was cancelled.")
    }

    func testAnAnswerThatWasLostIsLookedUpBeforeItsCalledAProblem() async throws {
        let mac = try await mac(keys: ["hd_one"]), store = AppStore()
        try await pair(store, mac, device: "hd_one")
        mac.give("/app/updates/bridge", plugin(["waits": true, "request": NSNull()]))
        await store.refreshPluginUpdate(now: true)
        mac.hold("/updates/bridge")
        let tap = Task { await store.installPluginUpdate() }
        try await until("the tap arrived") { mac.heldCount == 1 }
        mac.answerOddly("/app/updates/bridge", 502)
        mac.letGo(0)
        try await until("it looked again") { mac.heldCount == 1 }
        mac.answerOddly("/app/updates/bridge", nil)
        mac.give("/app/updates/bridge", plugin(["waits": true, "request": ["stage": "waiting"]]))
        mac.letGo()
        await tap.value
        XCTAssertNil(store.pluginProblem)
        XCTAssertEqual(store.pluginUpdate?.request?.waiting, true)
        mac.answerOddly("/app/updates/bridge/cancel", 502)
        await store.installPluginUpdate(cancel: true)
        XCTAssertNotNil(store.pluginProblem)
        mac.give("/app/updates/bridge", plugin(["waits": true, "request": ["stage": "cancelled", "since": Date.now.timeIntervalSince1970]]))
        await store.installPluginUpdate(cancel: true)
        XCTAssertNil(store.pluginProblem)
        XCTAssertEqual(store.pluginProgress, "The update was cancelled.")
    }

    func testAnOlderBridgeStillUpdates() async throws {
        let mac = try await mac(keys: ["hd_one"]), store = AppStore()
        try await pair(store, mac, device: "hd_one")
        mac.give("/app/updates/bridge", plugin(["ok": true]))
        await store.refreshPluginUpdate(now: true)
        await store.installPluginUpdate()
        XCTAssertTrue(store.pluginUpdating)
        XCTAssertEqual(store.pluginProgress, "Updating. Bots will be back in a minute or two.")
    }

    private func until(_ what: String, _ done: () -> Bool) async throws {
        for _ in 0..<100 where !done() { try await Task.sleep(for: .milliseconds(50)) }
        XCTAssertTrue(done(), what)
    }

    // MARK: Pairing

    func testPairingAnotherServerWithProfileKeysLeavesTheOldDeviceKeyBehind() async throws {
        let first = try await mac(keys: ["hd_first"]), second = try await mac(keys: ["key-default"], profiles: ["default"])
        let store = AppStore()
        try await pair(store, first, device: "hd_first")
        XCTAssertTrue(store.hasDeviceKey)
        first.forget()
        try await pair(store, second, keys: ["default": "key-default"])
        XCTAssertFalse(store.hasDeviceKey)
        XCTAssertEqual(store.api(for: "default")?.key, "key-default")
        XCTAssertEqual(store.api(for: "default")?.viaBridge, false)
        XCTAssertEqual(store.bots.map(\.profile), ["default"])
        XCTAssertFalse(second.requests.contains { $0.key == "hd_first" }, "The old key went to the new server")
        try await until("The old server takes the device off its list") { first.requests.contains { $0.path == "/app/access/revoke" } }
    }

    func testPairingTheSameServerAgainKeepsADeviceKeyThatWorks() async throws {
        let one = try await mac(keys: ["hd_one", "key-default", "key-family"])
        let store = AppStore()
        try await pair(store, one, device: "hd_one")
        try await pair(store, one, keys: ["default": "key-default"])
        XCTAssertEqual(store.api(for: "default")?.key, "hd_one")
        XCTAssertNil(Keychain.read(account: "default"))
        XCTAssertEqual(Set(store.bots.map(\.profile)), ["default", "family"])
    }

    func testPairingMoreBotsKeepsThisDevicesKeyAndGivesTheNewOneBack() async throws {
        let one = try await mac(keys: ["hd_one", "hd_two"], profiles: ["default", "family", "travel"])
        let store = AppStore()
        try await pair(store, one, device: "hd_one")
        one.forget()
        // Even when it can't be given back, which leaves only an unused entry in the list.
        one.refusePath("/app/access/revoke", true)
        try await store.pair(PairingCode(url: one.address, bots: [.init(profile: "default"), .init(profile: "travel")], token: "hd_two", device: "d2"),
                             approvedHTTPOrigin: one.origin)
        XCTAssertEqual(store.api(for: "default")?.key, "hd_one")
        XCTAssertEqual(store.api(for: "travel")?.key, "hd_one")
        XCTAssertEqual(UserDefaults.standard.string(forKey: "deviceKeyID"), "d1")
        XCTAssertEqual(Set(store.bots.map(\.profile)), ["default", "family", "travel"])
        try await until("The new key is given back") { one.requests.contains { $0.path == "/app/access/revoke" } }
        let back = one.requests.filter { $0.path == "/app/access/revoke" }
        XCTAssertEqual(back.map(\.key), ["hd_two"])
        XCTAssertEqual(back.first.flatMap { try? JSONSerialization.jsonObject(with: $0.body) as? [String: String] }, ["id": "d2"])
    }

    func testAFreshKeyReplacesOneTheServerNoLongerTakes() async throws {
        let one = try await mac(keys: ["hd_one", "hd_two"])
        let store = AppStore()
        try await pair(store, one, device: "hd_one")
        one.drop(key: "hd_one")
        one.forget()
        try await store.pair(PairingCode(url: one.address, bots: [.init(profile: "default")], token: "hd_two", device: "d2"),
                             approvedHTTPOrigin: one.origin)
        XCTAssertEqual(store.api(for: "default")?.key, "hd_two")
        XCTAssertEqual(UserDefaults.standard.string(forKey: "deviceKeyID"), "d2")
        XCTAssertFalse(one.requests.contains { $0.path == "/app/access/revoke" })
    }

    func testPairingTheSameServerAgainReplacesADeviceKeyItNoLongerTakes() async throws {
        let one = try await mac(keys: ["hd_one", "key-default", "key-family"])
        let store = AppStore()
        try await pair(store, one, device: "hd_one")
        one.drop(key: "hd_one")
        try await pair(store, one, keys: ["default": "key-default"])
        XCTAssertFalse(store.hasDeviceKey)
        XCTAssertEqual(store.api(for: "default")?.key, "key-default")
        // The bot only the old key opened is found again, with a key of its own.
        XCTAssertEqual(store.api(for: "family")?.key, "key-family")
    }

    // MARK: Choosing jobs on an approval

    private func chat(_ mac: FakeMac) async throws -> (AppStore, ChatModel) {
        let store = AppStore()
        try await pair(store, mac, device: "hd_one")
        var bot = Bot(profile: "family", name: "Family", shape: .drop, color: .white)
        bot.sessionId = "s1"
        return (store, ChatModel(bot: bot, store: store))
    }

    private func jobs(chooses: String = #", "choosesJobs": true"#, jobs: String? = nil, prompt: String = "p1") -> String {
        let listed = jobs ?? #"[{"index": 1, "name": "A", "summary": "a"}, {"index": 2, "name": "B", "summary": "b"}, {"index": 3, "name": "C", "summary": "c"}]"#
        return #"{"running": true, "generation": 4, "pending": [{"kind": "approval", "prompt_id": "\#(prompt)", "execution_generation": 4, "choices": ["once", "deny"], "jobs": \#(listed)}]\#(chooses)}"#
    }

    func testAllowSendsOnlyTheJobsKeptAndARefusalKeepsTheChoice() async throws {
        let one = try await mac(keys: ["hd_one"])
        let (store, chat) = try await chat(one)
        one.wait(on: jobs())
        await chat.refreshControls()
        let control = try XCTUnwrap(chat.pendingControl)
        XCTAssertNil(chat.jobsProblem)
        chat.toggleJob(2, of: control)
        one.refuseAnswers("Hermes couldn't complete that")
        chat.respond(choice: "once", to: control)
        try await until("The refusal is said") { chat.errorText != nil }
        XCTAssertEqual(one.sent("/controls/respond").last?["include"] as? [Int], [1, 3])
        // The card is back with the same one left out.
        XCTAssertEqual(chat.pendingControl, control)
        XCTAssertEqual(chat.jobsLeftOut, [2])
        // With every job left out there is nothing to allow.
        one.refuseAnswers(nil)
        one.forget()
        chat.toggleJob(1, of: control)
        chat.toggleJob(3, of: control)
        chat.respond(choice: "once", to: control)
        XCTAssertEqual(chat.pendingControl, control)
        chat.respond(choice: "deny", to: control)
        try await until("Deny is sent") { !one.sent("/controls/respond").isEmpty }
        XCTAssertEqual(one.sent("/controls/respond").count, 1)
        XCTAssertEqual(one.sent("/controls/respond")[0]["choice"] as? String, "deny")
        XCTAssertNil(one.sent("/controls/respond")[0]["include"])
        withExtendedLifetime(store) {}
    }

    func testJobsThatCantBeChosenHereCanOnlyBeDenied() async throws {
        let one = try await mac(keys: ["hd_one"])
        let (store, chat) = try await chat(one)
        for (state, words) in [(jobs(chooses: ""), "Update Hermit's setup"), (jobs(jobs: #"[{"name": "No number"}]"#), "Update Hermit to")] {
            one.wait(on: state)
            await chat.refreshControls()
            let control = try XCTUnwrap(chat.pendingControl)
            XCTAssertTrue(chat.jobsProblem?.contains(words) == true, chat.jobsProblem ?? "No problem")
            for choice in ["once", "session", "always"] { chat.respond(choice: choice, to: control) }
            XCTAssertEqual(chat.pendingControl, control)
        }
        XCTAssertTrue(one.sent("/controls/respond").isEmpty)
        chat.respond(choice: "deny", to: try XCTUnwrap(chat.pendingControl))
        try await until("Deny is sent") { one.sent("/controls/respond").count == 1 }
        withExtendedLifetime(store) {}
    }

    func testATapOnACardThatWasReplacedAnswersNothing() async throws {
        let one = try await mac(keys: ["hd_one"])
        let (store, chat) = try await chat(one)
        one.wait(on: jobs())
        await chat.refreshControls()
        let shown = try XCTUnwrap(chat.pendingControl)
        one.wait(on: jobs(prompt: "p2"))
        await chat.refreshControls()
        chat.respond(choice: "once", to: shown)
        XCTAssertEqual(chat.pendingControl?.promptId, "p2")
        XCTAssertTrue(one.sent("/controls/respond").isEmpty)
        // Nor does a tap on one of its rows change the new one's jobs.
        chat.toggleJob(2, of: shown)
        XCTAssertEqual(chat.jobsLeftOut, [])
        withExtendedLifetime(store) {}
    }

    func testALateFailureNeverCoversWhatCameNext() async throws {
        let one = try await mac(keys: ["hd_one"])
        let (store, chat) = try await chat(one)
        one.refuseAnswers("Hermes couldn't complete that")
        // A newer approval is on screen by the time the answer fails.
        one.wait(on: jobs())
        await chat.refreshControls()
        one.hold("/controls/respond")
        chat.respond(choice: "once", to: try XCTUnwrap(chat.pendingControl))
        try await until("The answer is on its way") { one.heldCount == 1 }
        one.wait(on: jobs(prompt: "p2"))
        await chat.refreshControls()
        one.letGo()
        try await until("The failure is said") { chat.errorText != nil }
        XCTAssertEqual(chat.pendingControl?.promptId, "p2")
        // The chat has moved to another conversation by then.
        chat.errorText = nil
        one.hold("/controls/respond")
        chat.respond(choice: "once", to: try XCTUnwrap(chat.pendingControl))
        try await until("The answer is on its way") { one.heldCount == 1 }
        one.wait(on: #"{"running": false, "generation": 4, "pending": []}"#)
        chat.open(session: "s2")
        XCTAssertEqual(chat.bot.sessionId, "s2")
        one.letGo()
        try await until("The answer arrived") { one.sent("/controls/respond").count == 2 }
        try await Task.sleep(for: .milliseconds(400))
        XCTAssertNil(chat.pendingControl)
        XCTAssertNotEqual(chat.errorText, "Hermes couldn't complete that")
        withExtendedLifetime(store) {}
    }

    /// From this bridge as a refusal, and from an older one, or Hermes itself, as a success that says so.
    func testAnAnswerThatCameSecondIsNeverASuccess() async throws {
        for isOlder in [false, true] {
            let one = try await mac(keys: ["hd_one"])
            let (store, chat) = try await chat(one)
            let api = try XCTUnwrap(store.api(for: "family"))
            if isOlder {
                one.give("/app/controls/respond", ["status": "already_resolved", "prompt_id": "p1"])
                for run in ["approval", "clarify"] { one.give("/app/hermes/family/v1/runs/r1/\(run)", ["status": "already_resolved"]) }
            } else {
                one.refuseAnswers("That was already answered.", code: "already_answered")
            }
            one.wait(on: jobs())
            await chat.refreshControls()
            let control = try XCTUnwrap(chat.pendingControl)
            chat.respond(choice: "once", to: control)
            try await until("It's said") { chat.errorText != nil }
            XCTAssertEqual(chat.errorText, "That was already answered.")
            XCTAssertNil(chat.pendingControl, "The card came back")
            // From a notification, an activity or a widget, even while the computer still lists it.
            let outcome = await ApprovalAnswer.send(allow: false, session: "s1", prompt: "p1", generation: 4, api: api)
            XCTAssertEqual(outcome, .expired(running: true))
            if isOlder {
                for answer in [{ try await api.approve(run: "r1", control: control, choice: "once") },
                               { try await api.clarify(run: "r1", control: control, answer: "A") }] as [() async throws -> Void] {
                    do {
                        try await answer()
                        XCTFail("A side chat's answer counted as taken")
                    } catch { XCTAssertEqual((error as? APIError)?.isAlreadyAnswered, true) }
                }
            }
            withExtendedLifetime(store) {}
        }
    }

    /// An older Mac still puts Allow on the notification, the Live Activity and the widget.
    func testAllowWithNoRoomToChooseSendsPeopleToTheChat() async throws {
        let one = try await mac(keys: ["hd_one"])
        let (store, _) = try await chat(one)
        let api = try XCTUnwrap(store.api(for: "family"))
        one.wait(on: jobs(chooses: ""))
        one.refuseAnswers("Hermes couldn't complete that")
        let allowed = await ApprovalAnswer.send(allow: true, session: "s1", prompt: "p1", generation: 4, api: api)
        XCTAssertEqual(allowed, .choose)
        let denied = await ApprovalAnswer.send(allow: false, session: "s1", prompt: "p1", generation: 4, api: api)
        XCTAssertEqual(denied, .failed(.refused))
        XCTAssertNil(one.sent("/controls/respond")[0]["include"])
    }

    // MARK: Where a routine's results go

    func testSavingARoutineSaysWhereResultsGoOnlyWhenItShould() async throws {
        let one = try await mac(keys: ["hd_one"])
        let (store, _) = try await chat(one)
        let api = try XCTUnwrap(store.api(for: "family"))
        func job(_ deliver: String) throws -> Job {
            try JSONDecoder().decode(Job.self, from: Data(#"{"id": "j1", "name": "Sweep", "prompt": "Look.", "schedule_display": "0 8 * * *", "deliver": "\#(deliver)"}"#.utf8))
        }
        var made = RoutineDraft(profile: "family")
        made.name = " Sweep "
        made.prompt = "Look."
        try await made.send(to: api)
        XCTAssertEqual(one.sent("/api/jobs").last?["deliver"] as? String, "bot-chat")
        XCTAssertEqual(one.sent("/api/jobs").last?["name"] as? String, "Sweep")
        for deliver in ["local", "telegram:12", "bot-chat"] {
            try await RoutineDraft(profile: "family", job: job(deliver)).send(to: api)
            XCTAssertNil(one.sent("/api/jobs/j1").last?["deliver"], deliver)
        }
        var moved = try RoutineDraft(profile: "family", job: job("local"))
        moved.movesToChat = true
        try await moved.send(to: api)
        XCTAssertEqual(one.sent("/api/jobs/j1").last?["deliver"] as? String, "bot-chat")
    }

    // MARK: Opening Morning brief

    /// Shows the page with this brief already set up, and returns what it changed.
    private func openBrief(deliver: String, prompt: String = MorningBrief.prompt) async throws -> [[String: Any]] {
        let one = try await mac(keys: ["hd_one"])
        let (store, _) = try await chat(one)
        // Not the page's own 7:30 on weekdays, so filling it in changes both.
        let job: [String: Any] = ["id": "j1", "name": "Morning brief", "prompt": prompt, "deliver": deliver,
                                  "schedule": ["kind": "cron", "expr": "15 6 * * *"]]
        for bot in store.bots { one.give("/app/hermes/\(bot.profile)/api/jobs", ["jobs": bot.profile == "family" ? [job] : []]) }
        one.forget()
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 800))
        window.rootViewController = UIHostingController(rootView: MorningBriefView().environment(store))
        window.isHidden = false
        defer { window.isHidden = true }
        try await until("It looked for the brief") { one.requests.contains { $0.path.hasSuffix("/family/api/jobs") } }
        try await Task.sleep(for: .seconds(1))
        return one.sent("/api/jobs/j1")
    }

    func testOpeningMorningBriefChangesOnlyWhatIsBroken() async throws {
        for deliver in ["bot-chat", "telegram:12", "bot-chat,telegram", "bot-chat:sales"] {
            let changed = try await openBrief(deliver: deliver)
            XCTAssertTrue(changed.isEmpty, "\(deliver): \(changed)")
        }
        let kept = try await openBrief(deliver: "local")
        XCTAssertEqual(kept as? [[String: String]], [["deliver": "bot-chat"]])
        let shipped = try XCTUnwrap(MorningBrief.shippedBefore.first)
        let old = try await openBrief(deliver: "telegram:12", prompt: shipped + "\n")
        XCTAssertEqual(old as? [[String: String]], [["prompt": MorningBrief.prompt]])
    }

    func testOpeningMorningBriefKeepsInstructionsSomeoneWrote() async throws {
        let own = "Write my morning brief for today, in French. Start with the weather."
        let untouched = try await openBrief(deliver: "bot-chat", prompt: own)
        XCTAssertTrue(untouched.isEmpty, "\(untouched)")
        let shipped = try XCTUnwrap(MorningBrief.shippedBefore.first)
        let edited = try await openBrief(deliver: "bot-chat", prompt: shipped + " Add one joke.")
        XCTAssertTrue(edited.isEmpty, "\(edited)")
        let kept = try await openBrief(deliver: "local", prompt: own)
        XCTAssertEqual(kept as? [[String: String]], [["deliver": "bot-chat"]])
    }

    func testANewTimeKeepsWhereTheBriefGoes() async throws {
        let one = try await mac(keys: ["hd_one"])
        let (store, _) = try await chat(one)
        one.give("/app/hermes/family/api/jobs/j1", [:])
        try await XCTUnwrap(store.api(for: "family")).updateJob("j1", schedule: "0 9 * * *")
        XCTAssertEqual(one.sent("/api/jobs/j1") as? [[String: String]], [["schedule": "0 9 * * *"]])
    }

    // MARK: Moving to a key of its own

    func testADeviceOnSharedKeysMovesToItsOwnWithoutPairingAgain() async throws {
        let one = try await mac(keys: ["key-default", "key-family"])
        let store = AppStore()
        try await pair(store, one, keys: ["default": "key-default", "family": "key-family"])
        await store.moveToOwnKey()
        XCTAssertEqual(store.api(for: "default")?.key, "hd_new")
        XCTAssertEqual(store.api(for: "family")?.viaBridge, true)
        XCTAssertNil(Keychain.read(account: "default"))
        XCTAssertNil(Keychain.read(account: "family"))
        XCTAssertEqual(Set(store.bots.map(\.profile)), ["default", "family"])
        one.forget()
        await store.moveToOwnKey()
        XCTAssertFalse(one.requests.contains { $0.path == "/app/access/enroll" }, "It asked for a second key")
    }

    func testAKeyThatDoesntWorkIsHandedBackAndTheSharedOnesStay() async throws {
        let one = try await mac(keys: ["key-default"], profiles: ["default"])
        let store = AppStore()
        try await pair(store, one, keys: ["default": "key-default"])
        one.handOutKeysThatFail()
        await store.moveToOwnKey()
        await store.moveToOwnKey()
        XCTAssertFalse(store.hasDeviceKey)
        XCTAssertEqual(store.api(for: "default")?.key, "key-default")
        XCTAssertEqual(one.requests.filter { $0.path == "/app/access/enroll" }.count, 1, "It's tried once a day")
        XCTAssertEqual(one.requests.filter { $0.path == "/app/access/revoke" }.map(\.key), ["hd_new"], "Only a device's own key can give it back")
        XCTAssertFalse(store.needsPairingAgain)
    }

    func testAComputerThatRefusesSharedKeysSaysToPairAgain() async throws {
        let one = try await mac(keys: ["key-default"], profiles: ["default"])
        let store = AppStore()
        try await pair(store, one, keys: ["default": "key-default"])
        one.takeOnlyOwnKeys()
        await store.moveToOwnKey()
        XCTAssertTrue(store.needsPairingAgain)
        XCTAssertEqual(store.loadError?.contains("again in Settings"), true)
        XCTAssertFalse(one.requests.contains { $0.path == "/app/access/enroll" })
        await store.refresh()
        XCTAssertEqual(store.loadError?.contains("again in Settings"), true, "A refresh hid it")
    }

    // MARK: Removing and leaving

    func testARemovedBotStaysAwayUntilItIsPairedAgain() async throws {
        let one = try await mac(keys: ["key-default", "key-family"])
        let store = AppStore()
        try await pair(store, one, keys: ["default": "key-default", "family": "key-family"])
        store.remove(try XCTUnwrap(store.bots.first { $0.profile == "family" }))
        await store.refresh(fresh: true)
        XCTAssertEqual(store.bots.map(\.profile), ["default"])
        // The next launch knows too.
        let later = AppStore()
        await later.refresh(fresh: true)
        XCTAssertEqual(later.bots.map(\.profile), ["default"])
        try await pair(store, one, keys: ["family": "key-family"])
        await store.refresh(fresh: true)
        XCTAssertEqual(Set(store.bots.map(\.profile)), ["default", "family"])
    }

    func testDisconnectLeavesNothingFromTheChats() async throws {
        let one = try await mac(keys: ["key-default", "key-family"])
        let store = AppStore()
        try await pair(store, one, keys: ["default": "key-default"])
        let bot = try XCTUnwrap(store.bots.first), defaults = UserDefaults.standard
        ChatCache.save(Data(#"{"data":[]}"#.utf8), session: "leaving")
        let cached = await ChatCache.snapshot(session: "leaving")
        XCTAssertNotNil(cached)
        defaults.set(["1": "Yes"], forKey: "answeredCards.leaving")
        defaults.set(Data(), forKey: "editedCards.leaving")
        defaults.set(["1"], forKey: "soloTaken.leaving")
        PhotoCache.images["leaving.jpg"] = UIImage()
        let card = try JSONDecoder().decode(RichCard.self, from: Data(#"{"title": "Acme deal"}"#.utf8))
        Pins.pin(card, bot: bot)
        store.addGroup(try JSONDecoder().decode(GroupRoom.self, from: Data(#"{"id": "g", "name": "Sales", "members": []}"#.utf8)))
        store.updateSummary(bot, preview: "Private", date: .now, read: false)
        store.disconnect()
        let left = await ChatCache.snapshot(session: "leaving")
        XCTAssertNil(left)
        XCTAssertNil(defaults.object(forKey: "answeredCards.leaving"))
        XCTAssertNil(defaults.object(forKey: "editedCards.leaving"))
        XCTAssertNil(defaults.object(forKey: "soloTaken.leaving"))
        XCTAssertNil(defaults.object(forKey: "summaries"))
        XCTAssertNil(PhotoCache.images["leaving.jpg"])
        XCTAssertTrue(PinnedCard.load().isEmpty)
        XCTAssertTrue(store.groups.isEmpty && store.overview == nil && store.summaries.isEmpty)
        XCTAssertEqual(InboxSnapshot.load()?.items.count ?? 0, 0)
        XCTAssertNil(Keychain.read(account: "default"))
    }

    // MARK: Switches

    func testASwitchTurnedOffOutOfReachIsSentOnTheNextRefresh() async throws {
        let one = try await mac(keys: ["key-default", "key-family"])
        one.set("notes", true)
        let store = AppStore()
        try await pair(store, one, keys: ["default": "key-default"])
        try await until("The Mac's switch is taken") { UserDefaults.standard.bool(forKey: Integrations.notes) }
        one.set(reachable: false)
        UserDefaults.standard.set(false, forKey: Integrations.notes)
        store.syncIntegrations(changed: ["notes"])
        try await until("The row says so") { store.switchNote("notes")?.contains("still on there") == true }
        // Closed and opened again meanwhile.
        let later = AppStore()
        XCTAssertNotNil(later.switchNote("notes"))
        one.set(reachable: true)
        await later.refresh(fresh: true)
        try await until("The Mac has it") { one.switches["notes"] == false && later.switchNote("notes") == nil }
        XCTAssertFalse(UserDefaults.standard.bool(forKey: Integrations.notes))
        XCTAssertTrue(later.unsentSwitches.isEmpty)
    }

    func testARefusedSwitchGoesBackAndSaysWhy() async throws {
        let one = try await mac(keys: ["key-default", "key-family"])
        one.refuse(["terminal"])
        let store = AppStore()
        try await pair(store, one, keys: ["default": "key-default"])
        // One off at the same time isn't held back by the refusal.
        UserDefaults.standard.set(true, forKey: Integrations.terminal)
        UserDefaults.standard.set(false, forKey: Integrations.macCalls)
        store.syncIntegrations(changed: ["terminal", "macCalls"])
        try await until("The reason shows") { store.switchNote("terminal") == "Allow this device on your Mac first." }
        XCTAssertFalse(UserDefaults.standard.bool(forKey: Integrations.terminal))
        XCTAssertEqual(one.switches["macCalls"], false)
        // The row going back to off isn't a change of its own.
        one.forget()
        store.syncIntegrations(changed: ["terminal"])
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertFalse(one.requests.contains { $0.path == "/app/integrations" })
        XCTAssertNotNil(store.switchNote("terminal"))
        XCTAssertTrue(store.unsentSwitches.isEmpty)
    }
}

import Foundation
import UserNotifications
import XCTest
@testable import Hermit

/// What a notification says while Hermit's own lock is on. `NotificationService.swift` here is a link to the
/// extension's own file, which a test can't load any other way. Part of `PairedMacTests` because those run one at a
/// time, and the lock is one setting for the whole app.
extension PairedMacTests {
    private func locked(_ on: Bool, _ store: AppStore) {
        UserDefaults.standard.set(on, forKey: "appLock")
        store.lockChanged()
    }

    private func unlockAfterwards() {
        addTeardownBlock { @MainActor in
            UserDefaults.standard.removeObject(forKey: "appLock")
            AppStore().lockChanged()
        }
    }

    private func request(_ fields: [String: Any], category: String) -> UNNotificationRequest {
        let content = UNMutableNotificationContent()
        content.title = "Sales"
        content.subtitle = "Morning brief"
        content.body = "Run the export script for the Acme deal"
        content.categoryIdentifier = category
        content.threadIdentifier = "sales"
        content.sound = .default
        content.badge = 2
        content.userInfo = fields["enc"] == nil ? fields.merging(["profile": "sales", "session": "s1"]) { $1 } : fields
        return UNNotificationRequest(identifier: "n", content: content, trigger: nil)
    }

    private func delivered(_ fields: [String: Any], category: String) async -> UNNotificationContent {
        let request = request(fields, category: category)
        let service = NotificationService()
        return await withCheckedContinuation { done in
            service.didReceive(request) { shown in
                nonisolated(unsafe) let shown = shown
                done.resume(returning: shown)
            }
        }
    }

    func testALockedHermitsNotificationsSayOnlyThatItHasSomething() async throws {
        unlockAfterwards()
        let store = AppStore()
        locked(true, store)
        let question: [String: Any] = ["card": "7", "title": "Send it to Dana?", "options": [["label": "Send", "message": "Send it"]]]
        let face = UIGraphicsImageRenderer(size: CGSize(width: 8, height: 8)).pngData { _ in }.base64EncodedString()
        for (category, fields) in [("hermit.approval", ["prompt": "p1", "generation": 4]), ("hermit.question", question),
                                   ("hermit.reply", ["avatar": face]), ("hermit.brief", [:])] as [(String, [String: Any])] {
            let shown = await delivered(fields, category: category)
            XCTAssertEqual([shown.title, shown.subtitle, shown.body], ["Hermit", "", "Something came in. Open Hermit to see it."])
            XCTAssertEqual(shown.categoryIdentifier, "", category)
            XCTAssertEqual(shown.threadIdentifier, "hermit")
            XCTAssertEqual(shown.badge, 2)
            XCTAssertNotNil(shown.sound)
            // A tap still opens its chat, and nothing else came along.
            XCTAssertEqual(shown.userInfo as? [String: String], ["profile": "sales", "session": "s1"])
        }
        let guide = await delivered(["screen": "watch-guide"], category: "")
        XCTAssertEqual(guide.userInfo["screen"] as? String, "watch-guide")
        // Sealed, and this phone can't open it, as before its first unlock. Where a tap goes is sealed too, so it
        // opens only Hermit.
        let sealed = await delivered(["enc": Data(count: 64).base64EncodedString()], category: "hermit.approval")
        XCTAssertEqual([sealed.title, sealed.body, sealed.categoryIdentifier], ["Hermit", "Something came in. Open Hermit to see it.", ""])
        XCTAssertTrue(sealed.userInfo.isEmpty)
    }

    /// The lock turned on while a notification is being made ready: each answer is one look at it.
    func testALockTurnedOnMeanwhileStillHidesIt() async throws {
        let face = UIGraphicsImageRenderer(size: CGSize(width: 8, height: 8)).pngData { _ in }.base64EncodedString()
        let options: [String: Any] = ["options": [["label": "Send", "message": "Send it"]]]
        for (fields, category, looks) in [(options, "hermit.question", [false, true]), (["avatar": face], "hermit.reply", [false, false, true])]
            as [([String: Any], String, [Bool])] {
            let service = NotificationService(), left = Looks(looks)
            service.isLocked = { left.next() }
            let request = request(fields, category: category)
            let shown: UNNotificationContent = await withCheckedContinuation { done in
                service.didReceive(request) { shown in
                    nonisolated(unsafe) let shown = shown
                    done.resume(returning: shown)
                }
            }
            XCTAssertEqual([shown.title, shown.subtitle, shown.body, shown.categoryIdentifier],
                           ["Hermit", "", "Something came in. Open Hermit to see it.", ""], category)
        }
        // Out of time, which hands over the push as it came.
        let service = NotificationService(), left = Looks([false, false, true])
        service.isLocked = { left.next() }
        var last: UNNotificationContent?
        service.didReceive(request([:], category: "hermit.approval")) { last = $0 }
        XCTAssertEqual(last?.title, "Sales")
        service.serviceExtensionTimeWillExpire()
        XCTAssertEqual([last?.title, last?.categoryIdentifier], ["Hermit", ""])
    }

    private final class Looks: @unchecked Sendable {
        private let lock = NSLock()
        private var answers: [Bool]
        init(_ answers: [Bool]) { self.answers = answers }
        func next() -> Bool { lock.withLock { answers.count > 1 ? answers.removeFirst() : answers[0] } }
    }

    func testWithTheLockOffANotificationIsAsItWas() async throws {
        unlockAfterwards()
        let store = AppStore()
        locked(true, store)
        locked(false, store)
        let shown = await delivered(["prompt": "p1", "generation": 4], category: "hermit.approval")
        XCTAssertEqual([shown.title, shown.subtitle, shown.body], ["Sales", "Morning brief", "Run the export script for the Acme deal"])
        XCTAssertEqual(shown.categoryIdentifier, "hermit.approval")
        XCTAssertEqual(shown.userInfo["prompt"] as? String, "p1")
    }

    /// An update finds the lock already on, with the widgets told long ago. Deleting Hermit turns the lock off and
    /// leaves the keychain as it was.
    func testNotificationsFollowTheLockWhateverTheWidgetsWereTold() {
        unlockAfterwards()
        let store = AppStore()
        UserDefaults.standard.set(true, forKey: "appLock")
        WidgetLock.set(true)
        WidgetLock.setHidesNotices(false)
        store.lockChanged()
        XCTAssertTrue(WidgetLock.hidesNotices)
        UserDefaults.standard.set(false, forKey: "appLock")
        WidgetLock.set(false)
        store.lockChanged()
        XCTAssertFalse(WidgetLock.hidesNotices)
    }

    func testTheMacIsToldTheLockIsOnAndOffAgain() async throws {
        unlockAfterwards()
        let mac = try await mac(keys: ["hd_one"]), store = AppStore()
        try await pair(store, mac, device: "hd_one")
        mac.give("/app/devices", ["ok": true])
        UserDefaults.standard.set("ab12", forKey: "deviceToken")
        addTeardownBlock { UserDefaults.standard.removeObject(forKey: "deviceToken") }
        for on in [true, false] {
            mac.forget()
            locked(on, store)
            for _ in 0..<100 where mac.sent("/app/devices").isEmpty { try await Task.sleep(for: .milliseconds(50)) }
            XCTAssertEqual(mac.sent("/app/devices").last?["token"] as? String, "ab12")
            XCTAssertEqual(mac.sent("/app/devices").last?["locked"] as? Bool, on ? true : nil)
        }
    }

    private func wait(_ what: String, _ done: () -> Bool) async throws {
        for _ in 0..<100 where !done() { try await Task.sleep(for: .milliseconds(50)) }
        XCTAssertTrue(done(), what)
    }

    func testAnOlderRegistrationNeverLandsAfterTheLock() async throws {
        unlockAfterwards()
        let mac = try await mac(keys: ["hd_one"]), store = AppStore()
        try await pair(store, mac, device: "hd_one")
        mac.give("/app/devices", ["ok": true])
        UserDefaults.standard.set("ab12", forKey: "deviceToken")
        addTeardownBlock { UserDefaults.standard.removeObject(forKey: "deviceToken") }
        for on in [true, false] {
            mac.forget()
            mac.hold("/app/devices")
            let older = Task { await store.liveStartChanged() }
            try await wait("the older one is out") { mac.heldCount == 1 }
            locked(on, store)
            try await Task.sleep(for: .milliseconds(300))
            XCTAssertEqual(mac.heldCount, 1, "The newer one waits its turn")
            mac.letGo()
            await older.value
            XCTAssertEqual(mac.sent("/app/devices").map { $0["locked"] as? Bool ?? false }, [!on, on])
        }
    }

    func testARegistrationThatFailedIsSentAgain() async throws {
        unlockAfterwards()
        let mac = try await mac(keys: ["hd_one"]), store = AppStore()
        try await pair(store, mac, device: "hd_one")
        mac.give("/app/devices", ["ok": true])
        mac.give("/app/inbox/state", ["items": [[String: Any]]()])
        UserDefaults.standard.set("ab12", forKey: "deviceToken")
        addTeardownBlock { UserDefaults.standard.removeObject(forKey: "deviceToken") }
        for on in [true, false] {
            mac.set(reachable: false)
            mac.forget()
            locked(on, store)
            try await wait("it was tried") { mac.sent("/app/devices").count == 1 }
            try await Task.sleep(for: .milliseconds(300))
            mac.set(reachable: true)
            mac.forget()
            try await Task.sleep(for: .seconds(1.6))
            await store.refreshInbox()
            try await wait("it was sent again") { mac.sent("/app/devices").count == 1 }
            XCTAssertEqual(mac.sent("/app/devices")[0]["locked"] as? Bool ?? false, on)
        }
        // Nothing owed any more.
        mac.forget()
        try await Task.sleep(for: .seconds(1.6))
        await store.refreshInbox()
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertTrue(mac.sent("/app/devices").isEmpty)
    }

    func testALostAnswersNoteSaysNothingWhileLocked() {
        let info = NotificationActions.Info(["profile": "sales", "session": "s1", "prompt": "p1", "generation": 4], words: "Run the export script")
        let lost = NotificationActions.Lost.approval(allow: true, .failed(.notSent))
        let open = NotificationActions.note(lost, info: info, bot: "Sales", locked: false)
        XCTAssertEqual([open.title, open.body, open.categoryIdentifier], ["Sales", "Allow didn't go through. Run the export script", "hermit.approval"])
        let shut = NotificationActions.note(lost, info: info, bot: "Sales", locked: true)
        XCTAssertEqual([shut.title, shut.body, shut.categoryIdentifier], ["Hermit", "Something came in. Open Hermit to see it.", ""])
        // A reply that was typed is still put back in its chat.
        let reply = NotificationActions.note(.reply("See you at nine", .notSent), info: info, bot: "Sales", locked: true)
        XCTAssertFalse(reply.body.contains("nine"))
        let tapped = NotificationActions.Info(reply.userInfo, words: reply.body)
        XCTAssertEqual([tapped.profile, tapped.session, tapped.unsent], ["sales", "s1", "See you at nine"])
    }
}

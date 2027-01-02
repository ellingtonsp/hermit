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

    private func delivered(_ fields: [String: Any], category: String) async -> UNNotificationContent {
        let content = UNMutableNotificationContent()
        content.title = "Sales"
        content.subtitle = "Morning brief"
        content.body = "Run the export script for the Acme deal"
        content.categoryIdentifier = category
        content.threadIdentifier = "sales"
        content.sound = .default
        content.badge = 2
        content.userInfo = fields.merging(["profile": "sales", "session": "s1"]) { $1 }
        let request = UNNotificationRequest(identifier: "n", content: content, trigger: nil)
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
                                   ("hermit.reply", ["avatar": face]), ("hermit.brief", [:]),
                                   // Sealed, and this phone can't open it. The buttons are outside the seal.
                                   ("hermit.approval", ["enc": Data(count: 64).base64EncodedString()])] as [(String, [String: Any])] {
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

import Foundation
import Testing
import UIKit
import WebKit
@testable import Hermit

/// What a device keeps, and what it lets go of: the lock, the caches, switches the Mac hasn't got, and bots
/// taken off it.
@MainActor
@Suite(.serialized) struct KeepingAndLeavingTests {
    // MARK: The lock

    private func withLock(_ work: () async throws -> Void) async rethrows {
        let before = UserDefaults.standard.object(forKey: "appLock")
        UserDefaults.standard.set(true, forKey: "appLock")
        defer { UserDefaults.standard.set(before, forKey: "appLock") }
        try await work()
    }

    @Test func theLockCoversAPhoneThatIsNotInFrontAndAMacOnlyOnceLocked() {
        #expect(AppLock.covers(locked: true, enabled: true, active: true, isMac: false))
        #expect(AppLock.covers(locked: false, enabled: true, active: false, isMac: false))
        #expect(!AppLock.covers(locked: false, enabled: true, active: true, isMac: false))
        #expect(!AppLock.covers(locked: false, enabled: false, active: false, isMac: false))
        #expect(!AppLock.covers(locked: false, enabled: true, active: false, isMac: true))
        #expect(AppLock.covers(locked: true, enabled: true, active: false, isMac: true))
    }

    @Test func aCancelledPromptIsNotAskedAgainByItself() async {
        await withLock {
            var asks = 0
            let lock = AppLock { asks += 1; return false }
            lock.lock()
            await lock.ask()
            // The prompt going away makes the app active again.
            await lock.ask()
            #expect(asks == 1 && lock.isLocked)
            await lock.unlock()
            #expect(asks == 2)
            lock.lock()
            await lock.ask()
            #expect(asks == 3)
        }
    }

    @Test func aLateAnswerDoesNotOpenALaterLock() async {
        await withLock {
            var lock: AppLock!
            lock = AppLock {
                // Left and locked again while the prompt was up.
                lock.lock()
                return true
            }
            lock.lock()
            await lock.unlock()
            #expect(lock.isLocked)
        }
    }

    // MARK: Pictures and transcripts

    private func photo(_ side: CGFloat) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).image { _ in }
    }

    @Test func photosStopAtALimitAndTheLeastUsedGoFirst() {
        var shelf = PhotoShelf(limit: 3 * 100 * 100 * 4)
        for name in ["a", "b", "c"] { shelf[name] = photo(100) }
        _ = shelf["a"]
        shelf["d"] = photo(100)
        #expect(shelf["b"] == nil)
        #expect(shelf["a"] != nil && shelf["c"] != nil && shelf["d"] != nil)
        for index in 0..<50 { shelf["\(index)"] = photo(100) }
        #expect(shelf.count == 3)
        shelf["huge"] = photo(400)
        #expect(shelf["huge"] != nil && shelf.count == 1)
    }

    @Test func aPhotoStillGoingUpIsKept() {
        var shelf = PhotoShelf(limit: 2 * 100 * 100 * 4, sending: 2)
        let sending = photo(100)
        shelf["local:1"] = sending
        for index in 0..<10 { shelf["\(index)"] = photo(100) }
        #expect(shelf["local:1"] != nil)
        // Uploaded, so it's under its path as well and the local one can go like any other.
        shelf["uploads/1.jpg"] = sending
        for index in 10..<20 { shelf["\(index)"] = photo(100) }
        #expect(shelf["local:1"] == nil)
        // Uploads that never finished don't pile up either.
        for index in 0..<30 { shelf["local:f\(index)"] = photo(100) }
        #expect(shelf.count <= 3)
    }

    @Test func onlyTheNewestTranscriptsAreKept() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "chats-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        for index in 0..<6 {
            for name in ["s\(index)", "s\(index)%2Ecalls"] {
                let file = folder.appending(path: name)
                try Data("x".utf8).write(to: file)
                try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: Double(1000 + index))], ofItemAtPath: file.path)
            }
        }
        ChatCache.trim(to: 2, in: folder)
        let left = try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted()
        #expect(left == ["s4", "s4%2Ecalls", "s5", "s5%2Ecalls"])
    }

    // MARK: Switches the Mac holds

    @Test func whatIsTurnedOffGoesFirstAndTogether() {
        #expect(AppStore.nextSwitches(["terminal": true, "notes": false, "messagesRead": false]) == ["messagesRead", "notes"])
        #expect(AppStore.nextSwitches(["terminal": true, "notes": true]) == ["notes"])
        #expect(AppStore.nextSwitches([:]).isEmpty)
    }

    @Test func onlyTheMacsOwnNoIsARefusal() {
        #expect(AppStore.isRefusal(APIError(status: 403, message: "Allow this iPhone on your Mac first.")))
        for status in [0, 401, 404, 429, 500, 502] { #expect(!AppStore.isRefusal(APIError(status: status, message: "Something"))) }
        // A proxy in between, with nothing to say for itself.
        #expect(!AppStore.isRefusal(APIError(status: 403, message: "Request failed (403)")))
        #expect(!AppStore.isRefusal(URLError(.timedOut)))
    }

    // MARK: Leaving

    @Test func aRemovedBotIsNotTakenForANewOne() {
        #expect(AppStore.newProfiles(["default", "family", "sales"], paired: ["default"], removed: ["family"]) == ["sales"])
    }

    @Test func aDeviceKeyBelongsToOneServer() throws {
        let url = try #require(URL(string: "https://mac.example:8444/"))
        #expect(AppStore.isSameServer("https://MAC.example:8444", url))
        #expect(!AppStore.isSameServer("https://mac.example", url))
        #expect(!AppStore.isSameServer("http://mac.example:8444", url))
        #expect(!AppStore.isSameServer("", url))
    }

    @Test func leavingTakesWhatCameFromChatsAndNotSettings() {
        for key in ["answeredCards.s1", "editedCards.s1", "soloTaken.s1", "invite.s1:4", "recap.seen.default:s1", "lastRead.x", "summaries"] {
            #expect(AppStore.isFromChats(key), "\(key)")
        }
        for key in ["appLock", "appearance", "integration.terminal", "recap.afterHours", "userName", "integration.invites"] {
            #expect(!AppStore.isFromChats(key), "\(key)")
        }
    }

    // MARK: Mini apps and updates

    @Test func aLinkOutOfAMiniAppIsAskedAbout() throws {
        let site = try #require(URL(string: "https://example.com/a?b=c"))
        #expect(MiniAppRules.leaving(site, type: .linkActivated) == .open(site))
        #expect(MiniAppRules.leaving(site, type: .other) == nil)
        #expect(MiniAppRules.leaving(try #require(URL(string: "tel:123")), type: .linkActivated) == nil)
    }

    @Test func anUpdateHasToBeSignedByAppleForTheTeamAndThisApp() {
        let rule = MacUpdater.requirement(id: "com.example.app")
        #expect(rule.hasPrefix("anchor apple generic and identifier \"com.example.app\" and "))
        #expect(rule.hasSuffix("certificate leaf[subject.OU] = \"\(MacUpdater.team)\""))
        #expect(!rule.contains("\n"))
        #expect(MacUpdater.stageScript.contains("-R=\"$4\""))
        #expect(!MacUpdater.stageScript.contains("TeamIdentifier"))
    }
}

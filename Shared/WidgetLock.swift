import Foundation

/// Whether Hermit's lock is on, where the widgets can see it. While it is, they and Live Activities show no names,
/// needs or cards, and the app keeps none of those in the group's copy.
enum WidgetLock {
    private static let key = "appLocked"

    static var isOn: Bool { UserDefaults(suiteName: AppIdentity.group)?.bool(forKey: key) ?? false }

    static func set(_ on: Bool) { UserDefaults(suiteName: AppIdentity.group)?.set(on, forKey: key) }

    /// The same for notifications. Their extension has the keychain group and not the app's, so it looks for this
    /// item, whose being there is the whole message. `NotificationService` spells the same name.
    private static let noticeAccount = "hermit.locked"

    static var hidesNotices: Bool { Keychain.read(account: noticeAccount) != nil }

    static func setHidesNotices(_ on: Bool) {
        if on { Keychain.save("on", account: noticeAccount) } else { Keychain.delete(account: noticeAccount) }
    }
}

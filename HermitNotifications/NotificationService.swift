import CryptoKit
import Intents
import Security
import UserNotifications

/// Runs on the phone before a push is shown. Presenting it as a message from the bot makes iOS
/// use the bot's face in place of the app icon. Any failure still shows the plain notification.
final class NotificationService: UNNotificationServiceExtension {
    private var deliver: ((UNNotificationContent) -> Void)?
    private var original: UNNotificationContent?
    /// Asked again each time something is handed over, since the lock can be turned on while this waits.
    var isLocked: @Sendable () -> Bool = { NotificationService.lockIsOn }

    override func didReceive(_ request: UNNotificationRequest,
                             withContentHandler contentHandler: @escaping (UNNotificationContent) -> Void) {
        let isLocked = isLocked
        // First, so nothing else about it is shown, kept or handed to Siri, and running out of time can't show it either.
        if isLocked() { return contentHandler(Self.hidden(Self.opened(request.content))) }
        deliver = contentHandler
        original = request.content
        let content = Self.withChoices(Self.opened(request.content))
        if isLocked() { return contentHandler(Self.hidden(content)) }
        guard let profile = content.userInfo["profile"] as? String,
              let encoded = content.userInfo["avatar"] as? String,
              let data = Data(base64Encoded: encoded) else {
            contentHandler(content)
            return
        }

        let face = INImage(imageData: data)
        let sender = INPerson(personHandle: INPersonHandle(value: profile, type: .unknown), nameComponents: nil,
                              displayName: content.title, image: face, contactIdentifier: nil,
                              customIdentifier: profile)
        let intent = INSendMessageIntent(recipients: nil, outgoingMessageType: .outgoingMessageText,
                                         content: content.body, speakableGroupName: nil,
                                         conversationIdentifier: profile, serviceName: nil, sender: sender,
                                         attachments: nil)
        intent.setImage(face, forParameterNamed: \.sender)
        let interaction = INInteraction(intent: intent, response: nil)
        interaction.direction = .incoming
        interaction.donate { _ in
            contentHandler(isLocked() ? Self.hidden(content) : (try? content.updating(from: intent)) ?? content)
        }
    }

    /// Whether Hermit's own lock is on: the app leaves an item in the shared keychain while it is (`WidgetLock`).
    /// Before the phone's first unlock iOS won't read the item out, but still says it's there. Anything else, such
    /// as no item, means the lock isn't known to be on.
    private static var lockIsOn: Bool {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "hermes.api-key",
                                    kSecAttrAccount as String: "hermit.locked", kSecReturnData as String: true]
        var found: AnyObject?
        return [errSecSuccess, errSecInteractionNotAllowed].contains(SecItemCopyMatching(query as CFDictionary, &found))
    }

    /// Only that Hermit has something: no bot, words, face or buttons. What a tap opens stays, and isn't shown.
    private static func hidden(_ content: UNNotificationContent) -> UNNotificationContent {
        let copy = content.mutableCopy() as? UNMutableNotificationContent ?? UNMutableNotificationContent()
        copy.title = "Hermit"
        copy.subtitle = ""
        copy.body = "Something came in. Open Hermit to see it."
        copy.categoryIdentifier = ""
        // One pile, since a pile for each bot would say how many.
        copy.threadIdentifier = "hermit"
        copy.attachments = []
        copy.userInfo = copy.userInfo.filter { ["profile", "session", "screen"].contains($0.key as? String) }
        return copy
    }

    /// A push through the relay arrives sealed. Without the key, it stays a plain "New message".
    private static func opened(_ content: UNNotificationContent) -> UNNotificationContent {
        guard let sealed = content.userInfo["enc"] as? String, let raw = Data(base64Encoded: sealed), raw.count > 28,
              let key = pushKey(), let box = try? AES.GCM.SealedBox(combined: raw),
              let plain = try? AES.GCM.open(box, using: SymmetricKey(data: key)),
              let fields = (try? JSONSerialization.jsonObject(with: plain)) as? [String: Any],
              let copy = content.mutableCopy() as? UNMutableNotificationContent else { return content }
        copy.title = fields["title"] as? String ?? copy.title
        copy.body = fields["body"] as? String ?? copy.body
        copy.subtitle = fields["subtitle"] as? String ?? ""
        copy.threadIdentifier = fields["thread"] as? String ?? copy.threadIdentifier
        var info = copy.userInfo
        info["enc"] = nil
        for (name, value) in fields where !["title", "body", "subtitle", "thread"].contains(name) { info[name] = value }
        copy.userInfo = info
        return copy
    }

    private static func pushKey() -> Data? {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "hermit.pushkey",
                                    kSecAttrAccount as String: "key", kSecAttrAccessGroup as String: "625KS7SUF9.\(Bundle.main.object(forInfoDictionaryKey: "HermitID") as? String ?? "com.ellington.hermit").shared",
                                    kSecReturnData as String: true]
        var found: AnyObject?
        return SecItemCopyMatching(query as CFDictionary, &found) == errSecSuccess ? found as? Data : nil
    }

    /// A question's choices become buttons. Categories are fixed per identifier, so each question gets its
    /// own, registered just before it's shown. Only the latest few are kept.
    private static func withChoices(_ content: UNNotificationContent) -> UNNotificationContent {
        guard content.categoryIdentifier == "hermit.question",
              let options = content.userInfo["options"] as? [[String: Any]], !options.isEmpty,
              let copy = content.mutableCopy() as? UNMutableNotificationContent else { return content }
        let identifier = "hermit.question.\(UUID().uuidString)"
        var actions: [UNNotificationAction] = options.prefix(3).enumerated().compactMap { index, option in
            (option["label"] as? String).map { UNNotificationAction(identifier: "option.\(index)", title: $0, options: []) }
        }
        actions.append(UNTextInputNotificationAction(identifier: "reply", title: "Reply", options: [],
                                                     textInputButtonTitle: "Send", textInputPlaceholder: "Reply"))
        let category = UNNotificationCategory(identifier: identifier, actions: actions, intentIdentifiers: [])
        let center = UNUserNotificationCenter.current()
        let registered = DispatchSemaphore(value: 0)
        center.getNotificationCategories { existing in
            let others = existing.filter { !$0.identifier.hasPrefix("hermit.question.") }
            let recent = existing.filter { $0.identifier.hasPrefix("hermit.question.") }.prefix(5)
            center.setNotificationCategories(others.union(recent).union([category]))
            registered.signal()
        }
        _ = registered.wait(timeout: .now() + 2)
        copy.categoryIdentifier = identifier
        return copy
    }

    override func serviceExtensionTimeWillExpire() {
        if let original { deliver?(isLocked() ? Self.hidden(Self.opened(original)) : original) }
    }
}

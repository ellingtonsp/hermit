import UserNotifications

/// Decisions answered from a notification: Allow or Deny, a question's choices, or a typed reply.
/// The bridge picks the buttons with the push's category. Live Activities only show progress.
enum NotificationActions {
    static let approval = "hermit.approval"
    static let reply = "hermit.reply"
    /// The morning brief: Call to talk it through with the bot, or Reply.
    static let brief = "hermit.brief"
    /// The Notification Service Extension builds this one per push, because the choices change each time.
    static let question = "hermit.question"

    /// Marks this phone's own note that an answer didn't go through.
    static let failedKey = "failed"

    static func register() { UNUserNotificationCenter.current().setNotificationCategories(categories) }

    static var categories: Set<UNNotificationCategory> {
        let reply = UNTextInputNotificationAction(identifier: "reply", title: "Reply", options: [],
                                                  textInputButtonTitle: "Send", textInputPlaceholder: "Reply")
        // Approving can run a command on the Mac, so the phone must be unlocked first.
        let allow = UNNotificationAction(identifier: "allow", title: "Allow", options: [.authenticationRequired])
        // First, and not marked destructive: Double Tap on a watch takes the first action that isn't.
        let deny = UNNotificationAction(identifier: "deny", title: "Deny", options: [.authenticationRequired])
        return [
            UNNotificationCategory(identifier: approval, actions: [deny, allow], intentIdentifiers: []),
            UNNotificationCategory(identifier: self.reply, actions: [reply], intentIdentifiers: []),
            UNNotificationCategory(identifier: brief, actions: [
                UNNotificationAction(identifier: "call", title: "Call", options: [.foreground], icon: UNNotificationActionIcon(systemImageName: "phone.fill")),
                reply,
            ], intentIdentifiers: []),
        ]
    }

    /// What a push carried, read before leaving the delegate's thread.
    struct Info: Sendable {
        let profile: String?
        let session: String?
        let prompt: String?
        let generation: Int?
        let options: [String]
        let card: String?
        let title: String?
        let labels: [String]
        /// What the notification said, such as the command an approval is for.
        let words: String
        /// From this phone's own note: a typed reply that didn't go through.
        let unsent: String?

        init(_ response: UNNotificationResponse) {
            self.init(response.notification.request.content.userInfo, words: response.notification.request.content.body)
        }

        init(_ info: [AnyHashable: Any], words: String) {
            self.words = info["words"] as? String ?? words
            unsent = info["unsent"] as? String
            profile = info["profile"] as? String
            session = info["session"] as? String
            prompt = info["prompt"] as? String
            generation = info["generation"] as? Int
            options = (info["options"] as? [[String: Any]] ?? []).compactMap { $0["message"] as? String }
            card = info["card"] as? String
            title = info["title"] as? String
            labels = (info["options"] as? [[String: Any]] ?? []).compactMap { $0["label"] as? String }
        }
    }

    /// What a failed answer tries to say again: what was tapped or typed, and how it was lost.
    enum Lost: Equatable {
        case reply(String, Delivery)
        case choice(String, Delivery)
        case approval(allow: Bool, ApprovalAnswer)
    }

    @MainActor
    static func perform(_ action: String, text: String?, info: Info) async {
        guard let profile = info.profile, let session = info.session else { return }
        let api = AppStore.shared.api(for: profile)
        switch action {
        case "allow", "deny":
            guard let prompt = info.prompt, let generation = info.generation else { return }
            let allow = action == "allow"
            var outcome = ApprovalAnswer.failed(.notSent)
            if let api { outcome = await .send(allow: allow, session: session, prompt: prompt, generation: generation, api: api) }
            if outcome != .answered { await say(.approval(allow: allow, outcome), info: info) }
        case "reply":
            guard let text, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
            if let lost = await start(text, session: session, api: api) { await say(.reply(text, lost), info: info) }
        default:
            guard action.hasPrefix("option."), let index = Int(action.dropFirst(7)), info.options.indices.contains(index) else { return }
            let label = info.labels.indices.contains(index) ? info.labels[index] : info.options[index]
            let input = ChatModel.withoutDecisions(info.options[index]) + "\n" + ChatModel.cardAnswerNote(title: info.title, choice: label)
            if let lost = await start(input, session: session, api: api) { return await say(.choice(label, lost), info: info) }
            // Only now: a card closed before its answer arrived left nothing to answer again.
            if let card = info.card { try? await api?.closeCard(session: session, card: card, dismissed: false) }
        }
    }

    /// Starts the bot's turn. Nil when it started, or how it was lost. Never sent twice, since one that timed out
    /// may have landed.
    private static func start(_ input: String, session: String, api: HermesAPI?) async -> Delivery? {
        guard let api else { return .notSent }
        do {
            _ = try await Delivery.within(Delivery.backgroundLimit) {
                try await api.startRun(input: ChatModel.withoutCalls(input), session: session)
            }
            return nil
        } catch {
            return Delivery(error)
        }
    }

    /// The note for an answer that didn't go through. Nothing else would say so: the notification is gone by then
    /// and the app may be closed. A tap opens that chat, with a typed reply back in its composer.
    @MainActor
    private static func say(_ lost: Lost, info: Info) async {
        let bot = AppStore.shared.bots.first { $0.profile == info.profile && $0.usesBotChat }?.name
        let content = note(lost, info: info, bot: bot, locked: AppLock.isOn)
        try? await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
    }

    static func note(_ lost: Lost, info: Info, bot: String?, locked: Bool) -> UNMutableNotificationContent {
        let content = UNMutableNotificationContent()
        content.sound = .default
        content.userInfo = userInfo(lost, info: info)
        // With Hermit's lock on, the same words as any other notification then (`NotificationService`), and no buttons.
        guard !locked else {
            content.title = "Hermit"
            content.body = "Something came in. Open Hermit to see it."
            return content
        }
        content.title = bot ?? "Hermit"
        content.body = body(lost, words: info.words, host: Host.name)
        // The buttons again, for an approval that still waits. Answering one twice does nothing more.
        if case .approval(_, .failed) = lost { content.categoryIdentifier = approval }
        return content
    }

    static func userInfo(_ lost: Lost, info: Info) -> [String: Any] {
        var fields: [String: Any] = [failedKey: true]
        fields["profile"] = info.profile
        fields["session"] = info.session
        switch lost {
        case .reply(let text, _): fields["unsent"] = text
        case .choice: break
        case .approval:
            fields["prompt"] = info.prompt
            fields["generation"] = info.generation
            fields["words"] = info.words
        }
        return fields
    }

    static func body(_ lost: Lost, words: String, host: String) -> String {
        switch lost {
        case .reply(let text, .unsure): "Your reply may not have gone through. Check the chat before sending it again: \(text)"
        case .reply(let text, _): "Your reply didn't go through: \(text)"
        case .choice(let label, .unsure): "Your answer may not have gone through. Check the chat before answering again: \(label)"
        case .choice(let label, _): "Your answer didn't go through: \(label)"
        case .approval(_, .expired): "That approval is no longer waiting."
        case .approval(_, .choose): "Nothing was scheduled yet. Open the chat to choose which jobs to keep."
        case .approval(let allow, .failed(.unsure)): "No answer from your \(host), so \(allow ? "Allow" : "Deny") may not have gone through. \(words)"
        case .approval(let allow, _): "\(allow ? "Allow" : "Deny") didn't go through. \(words)"
        }
    }
}

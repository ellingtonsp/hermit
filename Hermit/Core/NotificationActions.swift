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

    static func register() {
        let reply = UNTextInputNotificationAction(identifier: "reply", title: "Reply", options: [],
                                                  textInputButtonTitle: "Send", textInputPlaceholder: "Reply")
        // Approving can run a command on the Mac, so the phone must be unlocked first.
        let allow = UNNotificationAction(identifier: "allow", title: "Allow", options: [.authenticationRequired])
        let deny = UNNotificationAction(identifier: "deny", title: "Deny", options: [.authenticationRequired, .destructive])
        UNUserNotificationCenter.current().setNotificationCategories([
            UNNotificationCategory(identifier: approval, actions: [allow, deny], intentIdentifiers: []),
            UNNotificationCategory(identifier: self.reply, actions: [reply], intentIdentifiers: []),
            UNNotificationCategory(identifier: brief, actions: [
                UNNotificationAction(identifier: "call", title: "Call", options: [.foreground], icon: UNNotificationActionIcon(systemImageName: "phone.fill")),
                reply,
            ], intentIdentifiers: []),
        ])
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

        init(_ response: UNNotificationResponse) {
            let info = response.notification.request.content.userInfo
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

    @MainActor
    static func perform(_ action: String, text: String?, info: Info) async {
        guard let profile = info.profile, let session = info.session, let api = AppStore.shared.api(for: profile) else { return }
        switch action {
        case "allow", "deny":
            guard let prompt = info.prompt, let generation = info.generation else { return }
            try? await api.respondToApproval(session: session, prompt: prompt, generation: generation,
                                             choice: action == "allow" ? "once" : "deny")
        case "reply":
            guard let text, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
            _ = try? await api.startRun(input: text, session: session)
        default:
            guard action.hasPrefix("option."), let index = Int(action.dropFirst(7)), info.options.indices.contains(index) else { return }
            let label = info.labels.indices.contains(index) ? info.labels[index] : info.options[index]
            let input = info.options[index] + "\n" + ChatModel.cardAnswerNote(title: info.title, choice: label)
            _ = try? await api.startRun(input: input, session: session)
            if let card = info.card { try? await api.closeCard(session: session, card: card, dismissed: false) }
        }
    }
}

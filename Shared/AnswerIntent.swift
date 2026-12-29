#if !targetEnvironment(macCatalyst)
import AppIntents

/// Allow or Deny, tapped on a Live Activity or the inbox widget. A `LiveActivityIntent` runs in the app, which
/// holds the keys, so the app sets `answer` when it launches and the extension never calls it.
struct AnswerApprovalIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Answer a Bot"
    static let isDiscoverable = false
    /// Allowing can run a command on the Mac, so the phone must be unlocked first, as on the notification.
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    @Parameter(title: "Profile") var profile: String
    @Parameter(title: "Session") var session: String
    @Parameter(title: "Prompt") var prompt: String
    @Parameter(title: "Turn") var generation: Int
    @Parameter(title: "Allow") var allow: Bool

    init() {}

    init(profile: String, session: String, prompt: String, generation: Int, allow: Bool) {
        self.profile = profile
        self.session = session
        self.prompt = prompt
        self.generation = generation
        self.allow = allow
    }

    @MainActor static var answer: ((AnswerApprovalIntent) async -> Void)?

    @MainActor
    func perform() async throws -> some IntentResult {
        await Self.answer?(self)
        return .result()
    }
}
#endif

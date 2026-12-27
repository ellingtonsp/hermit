import Foundation
import Observation

/// What Hermit is for, as one loop: your agents notice, bring it to you, wait for your call, and you finish it.
/// The first screen, the first few minutes and Get more from Hermit all tell it in these words.
struct LoopStage: Identifiable, Equatable {
    let id: String
    let symbol: String
    let title: String
    let text: String

    static let headline = "Your agents come to you"
    static let promise = "They notice what matters, bring you what you need to know, and wait for your call before the next step. You finish it with a tap."

    static let insights = LoopStage(id: "Insights", symbol: "eye.fill", title: "They notice",
                                    text: "Say what matters in your own words. Your agents look out for it.")
    static let information = LoopStage(id: "Information", symbol: "rectangle.on.rectangle.fill", title: "They bring it to you",
                                       text: "What they find arrives as a card made for the subject, not a wall of text.")
    static let decisions = LoopStage(id: "Decisions", symbol: "tray.full.fill", title: "They wait for you",
                                     text: "When something needs you, it stays in Waiting on You until you deal with it.")
    static let actions = LoopStage(id: "Actions", symbol: "checkmark.circle.fill", title: "You finish it",
                                   text: "Send, accept or update right from the card.")
    static let all = [insights, information, decisions, actions]
}

/// The first few minutes with a Hermes just paired: say what matters, see a bot bring something and answer it,
/// set up the morning brief, and choose what's watched. Kept between launches, so it carries on where it stopped.
@MainActor
@Observable
final class Welcome {
    static let shared = Welcome()

    enum Step: String, CaseIterable {
        case matters, look, rhythm, watch
    }

    /// How the first look is going.
    enum Look: Equatable {
        case ready, looking
        case found(InboxState.Need)
        /// The bot finished without sending a card.
        case nothing
    }

    /// Where it stands. Nil when it was never started, or is finished.
    private(set) var step: Step? { didSet { defaults.set(step?.rawValue, forKey: "welcome.step") } }
    /// Over Home now. Put away, Home keeps a card that brings it back.
    var isShown = false
    /// Put away once, so notifications no longer wait for the step that explains them.
    private(set) var postponed: Bool { didSet { defaults.set(postponed, forKey: "welcome.postponed") } }
    /// Went through it before, on this device. Pairing again doesn't start it over.
    private(set) var finished: Bool { didSet { defaults.set(finished, forKey: "welcome.finished") } }
    /// Home offers Get more from Hermit until it's opened or put away.
    var offersGuide: Bool { didSet { defaults.set(offersGuide, forKey: "welcome.offersGuide") } }
    var profile: String { didSet { defaults.set(profile, forKey: "welcome.profile") } }
    var words: String { didSet { defaults.set(words, forKey: "welcome.words") } }
    /// When the bot was asked to look, and what was already waiting then.
    private(set) var askedAt: Date? { didSet { defaults.set(askedAt, forKey: "welcome.askedAt") } }
    private var before: [String] { didSet { defaults.set(before, forKey: "welcome.before") } }
    /// The card it brought was seen waiting, so its leaving means it was answered.
    private(set) var sawCard: Bool { didSet { defaults.set(sawCard, forKey: "welcome.sawCard") } }

    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        step = defaults.string(forKey: "welcome.step").flatMap(Step.init)
        postponed = defaults.bool(forKey: "welcome.postponed")
        finished = defaults.bool(forKey: "welcome.finished")
        offersGuide = defaults.bool(forKey: "welcome.offersGuide")
        profile = defaults.string(forKey: "welcome.profile") ?? ""
        words = defaults.string(forKey: "welcome.words") ?? ""
        askedAt = defaults.object(forKey: "welcome.askedAt") as? Date
        before = defaults.stringArray(forKey: "welcome.before") ?? []
        sawCard = defaults.bool(forKey: "welcome.sawCard")
    }

    /// iOS asks about notifications once, so it waits until there's a reason on screen to say yes.
    var holdsNotifications: Bool { !postponed && step != nil && step != .watch }

    func begin() {
        guard !finished else { return }
        step = .matters
        postponed = false
        askedAt = nil
        before = []
        sawCard = false
    }

    /// Under way and not put away, so it opens by itself.
    var isWaitingToShow: Bool { step != nil && !postponed && !isShown }

    #if DEBUG
    func debugBegin(at name: String) {
        finished = false
        begin()
        if let start = Step(rawValue: name) { step = start }
    }
    #endif

    func show() {
        guard step != nil else { return }
        isShown = true
    }

    func postpone() {
        isShown = false
        postponed = true
    }

    func advance() {
        guard let step, let index = Step.allCases.firstIndex(of: step) else { return }
        if index + 1 < Step.allCases.count { self.step = Step.allCases[index + 1] } else { finish() }
    }

    func back() {
        guard let step, let index = Step.allCases.firstIndex(of: step), index > 0 else { return }
        self.step = Step.allCases[index - 1]
    }

    func finish() {
        step = nil
        isShown = false
        finished = true
        offersGuide = true
    }

    /// Put away for good from Home. Settings still has the guide.
    func leave() {
        finish()
        offersGuide = false
    }

    /// Disconnected: nothing is left half done.
    func cancel() {
        step = nil
        isShown = false
        postponed = false
        offersGuide = false
        words = ""
        profile = ""
        askedAt = nil
        before = []
        sawCard = false
    }

    // MARK: The first look

    func asked(alreadyWaiting needs: [InboxState.Need], at now: Date = .now) {
        before = needs.map(Self.key)
        askedAt = now
        sawCard = false
    }

    func lookAgain() {
        askedAt = nil
        sawCard = false
    }

    /// `busy` is whether the bot is still working. A turn takes a moment to show as running, so a bot that looks
    /// idle straight after being asked hasn't finished yet.
    func look(needs: [InboxState.Need], busy: Bool, now: Date = .now) -> Look {
        guard let askedAt else { return .ready }
        if let need = needs.first(where: { !before.contains(Self.key($0)) }) { return .found(need) }
        return busy || now.timeIntervalSince(askedAt) < Self.settling ? .looking : .nothing
    }

    /// Notes the card once it's there, and moves on once it's been answered.
    func follow(needs: [InboxState.Need]) {
        guard step == .look, askedAt != nil else { return }
        let waiting = needs.contains { !before.contains(Self.key($0)) }
        if waiting { if !sawCard { sawCard = true } } else if sawCard { advance() }
    }

    static let settling: TimeInterval = 20

    private static func key(_ need: InboxState.Need) -> String { need.card ?? "\(need.kind):\(need.prompt ?? need.title)" }

    /// What the bot is asked. It looks with the access it already has, so nothing has to be switched on first,
    /// and it always has something to ask: what it found, or what to help with.
    static func request(words: String) -> String {
        let said = words.trimmingCharacters(in: .whitespacesAndNewlines)
        return """
        This is my first look at how you bring me things in Hermit. What matters to me: \(said.isEmpty ? "I haven't said yet." : said)

        Look with the tools and access you already have for one thing about that which needs a decision from me. \
        Then send me exactly one card with hermes_card: a short title, what you found, and two or three buttons for \
        what you could do next, each with a message. Don't make anything up. If you find nothing, or have nothing \
        connected to look in, make the card ask what you should help with first, with three buttons that fit what I \
        said. Only look: contact no one, and don't send, change or buy anything.
        """
    }

    static let ideas = ["Replies from customers who sound unhappy", "Anything from school that needs an answer",
                        "Meetings that clash or need preparing", "Bills, renewals and price rises"]

    /// Shown, marked as an example, when the first look brings nothing.
    static let example = RichCard(
        app: "Mail", title: "Dana sounds unhappy about the delay",
        body: "Dana wrote this morning: the order is a week late and nobody has told them why. A reply is ready that apologizes and gives the new date.",
        actions: [.init(label: "Not now", style: "secondary", message: "Not now."),
                  .init(label: "Send the reply", style: "primary", message: "Send the reply.")])
}

extension AppStore {
    /// What's waiting in a bot's main chat.
    func needs(of profile: String) -> [InboxState.Need] {
        bots.first { $0.profile == profile && $0.usesBotChat }?.sessionId.flatMap { inbox[$0]?.needs } ?? []
    }
}

/// The commands someone new to Hermes runs on their computer.
enum HermesSetup {
    static let installCommand = "curl -fsSL https://raw.githubusercontent.com/NousResearch/hermes-agent/main/scripts/install.sh | bash"
    static let bridgeCommand = "hermes plugins install ellingtonsp/hermit-bridge --enable && hermes hermit setup"
}

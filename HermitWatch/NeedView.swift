import SwiftUI
import WatchKit

/// One thing that needs you: an approval in full with Allow and Deny under it, or where to answer it.
struct NeedView: View {
    let need: WristSummary.Need
    /// Whether this is still on screen. Lowering the wrist puts it away, and an answer may be on its way then.
    let isShown: () -> Bool
    let done: () -> Void
    @Environment(PhoneLink.self) private var phone
    @State private var stage = Stage.loading
    /// Allow or Deny, while it's being checked and sent.
    @State private var busy = false
    @State private var note: String?

    /// As the last check has it. Nil once it's no longer waiting.
    private var current: WristSummary.Need? { phone.summary?.needs.first { $0.id == need.id } }
    private var name: String { (current ?? need).name }

    enum Stage: Equatable {
        case loading, silent
        case found(WristRequest)
        case answered(WristOutcome, allow: Bool)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    WristBotFace(bot: (current ?? need).bot, size: 28)
                    Text(name).font(.headline).lineLimit(2)
                }
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isHeader)
                if need.prompt == nil {
                    if !need.title.isEmpty { Text(need.title).privacySensitive() }
                    small(need.elsewhere)
                } else {
                    approval
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 4)
        }
        .task { if need.prompt != nil, stage == .loading { await load() } }
        .onDisappear { phone.answering = false }
    }

    @ViewBuilder private var approval: some View {
        switch stage {
        case .loading:
            HStack(spacing: 8) { ProgressView().frame(width: 22, height: 22); small("Getting the request…") }
        case .silent:
            small("Your iPhone didn't answer.")
            again
        case .found(.ready(let approval)):
            // Only reached while an answer is on its way, or after one: otherwise the screen is put away.
            if phone.summary?.stillShows(need) == true { ready(approval) } else if busy { sending } else {
                small(current?.elsewhere ?? WristOutcome.gone.words(allow: true))
            }
        case .found(.elsewhere(let why)): small(why.words)
        case .found(.gone): small(WristOutcome.gone.words(allow: true))
        case .found(.unreachable):
            small(WristProblem.hermes.words + ".")
            again
        case .found(.closed): small("Hermit is locked.")
        case .answered(let outcome, let allow):
            Label {
                Text(outcome.words(allow: allow)).font(outcome.settled ? .headline : .footnote)
            } icon: {
                Image(systemName: outcome.settled ? (allow ? "checkmark.circle.fill" : "xmark.circle.fill") : "exclamationmark.circle")
                    .foregroundStyle(outcome.settled ? (allow ? .green : .secondary) : Color.orange)
            }
            if outcome.canLookAgain { again }
        }
    }

    @ViewBuilder private func ready(_ approval: WristApproval) -> some View {
        if !approval.about.isEmpty { Text(approval.about).font(.body.weight(.medium)).privacySensitive() }
        if !approval.command.isEmpty {
            Text(approval.command).font(.system(.footnote, design: .monospaced))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(8)
                .background(.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                .privacySensitive()
        }
        // Under the words, so a long request is scrolled through first.
        if phone.summary?.approves == true {
            if let note { small(note) }
            if busy {
                sending
            } else {
                VStack(spacing: 6) {
                    Button { answer(approval, allow: true) } label: { Text("Allow").frame(maxWidth: .infinity) }.tint(.green)
                    Button { answer(approval, allow: false) } label: { Text("Deny").frame(maxWidth: .infinity) }
                }
                .buttonStyle(.bordered)
            }
        } else {
            small(WristOutcome.turnOn)
        }
    }

    private var sending: some View {
        HStack(spacing: 8) { ProgressView().frame(width: 22, height: 22); small("Sending…") }.frame(maxWidth: .infinity)
    }

    private var again: some View {
        Button("Check again") {
            stage = .loading
            Task { await load() }
        }
    }

    private func small(_ text: String) -> some View {
        Text(text).font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }

    private func load() async {
        guard let prompt = need.prompt, let bot = need.bot else { return }
        note = nil
        stage = await phone.request(bot: bot.id, prompt: prompt).map(Stage.found) ?? .silent
    }

    private func answer(_ approval: WristApproval, allow: Bool) {
        guard !busy else { return }
        busy = true
        phone.answering = true
        note = nil
        Task {
            defer { busy = false }
            switch await PhoneLink.check() {
            case .cancelled:
                phone.answering = false
                return note = "Nothing was sent. Unlock your watch to answer."
            case .unavailable:
                phone.answering = false
                return note = "To answer here, give this watch a passcode and turn on Wrist Detection, in the Watch app on your iPhone."
            case .passed: break
            }
            let outcome = await phone.answer(approval, allow: allow)
            stage = .answered(outcome, allow: allow)
            WKInterfaceDevice.current().play(outcome.settled ? .success : .failure)
            if !outcome.settled {
                if !isShown(), phone.summary?.state == .ready { phone.unsaid = "\(name): \(outcome.words(allow: allow))" }
                return
            }
            await phone.refresh()
            try? await Task.sleep(for: .seconds(1.2))
            if isShown() { done() }
        }
    }
}

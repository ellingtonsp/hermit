import SwiftUI

/// Ask a bot something from a project's or an area's page. It answers in its Bot Chat, told which page it came
/// from and where that work lives, and the cards it makes about it come back to the page.
struct NudgeSheet: View {
    /// The project it's about, or else the area, by name.
    let project: String?
    let area: String?
    /// Bots to offer first, most involved first. The rest follow.
    let suggested: [String]
    /// Opens the chat the bot answers in, closing the page behind it.
    var openChat: ((Bot) -> Void)? = nil
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var bot: String?
    @State private var text = ""
    @State private var sending = false
    @State private var asked: Bot?
    @State private var problem: String?
    @FocusState private var typing: Bool

    private var bots: [Bot] {
        let main = store.bots.filter { $0.sideChat != true }
        let first = suggested.compactMap { profile in main.first { $0.profile == profile } }
        return first + main.filter { bot in !first.contains { $0.profile == bot.profile } && bot.hidden != true }
    }

    private var asks: [String] {
        project != nil
            ? ["What's the latest?", "Check the meeting notes", "Draft my next step", "Update its record"]
            : ["What's new here?", "What's waiting on me?", "Check the meeting notes"]
    }

    private var chosen: Bot? { bots.first { $0.profile == bot } ?? bots.first }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    if let asked { sent(asked) } else { form }
                }
                .padding(16)
                .frame(maxWidth: 640)
                .frame(maxWidth: .infinity)
            }
            .foregroundStyle(Theme.primary)
            .background(Theme.surface)
            .navigationTitle(project.map { "Ask about \($0)" } ?? "Ask about \(area ?? "this area")")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(asked == nil ? "Cancel" : "Done") { dismiss() } }
                if asked == nil {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Send") { send() }
                            .disabled(sending || chosen == nil || text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .onAppear { typing = true }
    }

    private var form: some View {
        VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 10) {
                Text("Bot").font(.system(size: scaled(13), weight: .medium)).foregroundStyle(Theme.secondary)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(bots) { option in
                            let on = option.profile == chosen?.profile
                            Button {
                                Haptics.tap()
                                bot = option.profile
                            } label: {
                                HStack(spacing: 6) {
                                    BotFace(bot: option, size: 22).clipShape(Circle())
                                    Text(option.name).font(.system(size: scaled(14), weight: on ? .semibold : .regular))
                                }
                                .padding(.leading, 5).padding(.trailing, 11).padding(.vertical, 5)
                                .background(on ? Theme.fill : .clear, in: Capsule())
                                .overlay(Capsule().stroke(on ? Theme.primary.opacity(0.35) : Theme.hairline))
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(on ? .isSelected : [])
                        }
                    }
                }
            }
            TextField(project != nil ? "What should it do about \(project!)?" : "What should it look into?",
                      text: $text, axis: .vertical)
                .lineLimit(3...8)
                .focused($typing)
                .padding(12)
                .background(Theme.surfaceRaised, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Theme.hairline))
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(asks, id: \.self) { ask in
                        Button {
                            Haptics.tap()
                            text = ask
                        } label: {
                            Text(ask).font(.system(size: scaled(13)))
                                .padding(.horizontal, 11).padding(.vertical, 6)
                                .background(Theme.fill, in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            Text("It answers in its chat. Anything for you to decide or approve comes back here as a card, and nothing is sent until you tap.")
                .font(.system(size: scaled(13))).foregroundStyle(Theme.tertiary)
            if let problem { Text(problem).font(.system(size: scaled(14))).foregroundStyle(Theme.danger) }
        }
    }

    private func sent(_ bot: Bot) -> some View {
        VStack(spacing: 14) {
            BotFace(bot: bot, size: 56)
            Text("Sent to \(bot.name)").font(.system(size: scaled(17), weight: .semibold))
            Text("It's working on it in its chat. Cards about this come back to this page.")
                .font(.system(size: scaled(14))).foregroundStyle(Theme.secondary).multilineTextAlignment(.center)
            if let openChat {
                Button("Open its chat") {
                    dismiss()
                    openChat(bot)
                }
                .buttonStyle(.prominent)
                .padding(.top, 4)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 30)
    }

    private func send() {
        guard let api = store.bridgeAPI, let target = chosen else { return }
        let words = text.trimmingCharacters(in: .whitespacesAndNewlines)
        sending = true
        problem = nil
        Task {
            defer { sending = false }
            do {
                _ = try await api.nudge(project: project, area: project == nil ? area : nil, bot: target.profile, text: words)
                Haptics.success()
                asked = target
            } catch {
                problem = "Couldn't send it. " + AppStore.friendly(error)
            }
        }
    }
}

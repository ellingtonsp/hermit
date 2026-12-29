import SwiftUI

/// Settings → Card designs: every layout a bot saved for its cards, with a preview. Turning one off makes the bot
/// send a plain card instead, and deleting it lets the bot make it again from scratch.
struct CardDesignsView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var designs: [HermesAPI.CardDesign] = []
    @State private var loaded = false
    @State private var errorText: String?
    @State private var previewing: HermesAPI.CardDesign?
    @State private var deleting: HermesAPI.CardDesign?
    @State private var showNew = false

    /// Grouped by whose they are, shared ones last.
    private var owners: [String] {
        var seen = Set<String>()
        let all = designs.map(\.owner).filter { seen.insert($0).inserted }
        return all.filter { $0 != "shared" } + (all.contains("shared") ? ["shared"] : [])
    }

    private func ownerName(_ owner: String) -> String {
        owner == "shared" ? "Every bot" : store.bots.first { $0.profile == owner }?.name ?? store.botNames[owner] ?? Bot.displayName(for: owner)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                GlassCircleButton(systemName: "chevron.left", label: "Back") { dismiss() }
                Text("When a bot sends the same sort of card again and again, it can save the layout and send only the data. Ask any bot to make one, such as \"make a card for my expenses\". Turn one off and the bot sends a plain card instead.")
                    .font(.system(size: scaled(13)))
                    .foregroundStyle(Theme.secondary)
                SettingsCard {
                    Button { showNew = true } label: {
                        SettingsRow(title: "New Design", subtitle: "Ask a bot to make a card for something you check often")
                    }
                    .buttonStyle(.plain)
                }
                if let errorText {
                    Text(errorText).font(.system(size: scaled(14))).foregroundStyle(Theme.danger)
                }
                if loaded && designs.isEmpty {
                    Text("No card designs yet.").font(.system(size: scaled(15))).foregroundStyle(Theme.secondary)
                }
                ForEach(owners, id: \.self) { owner in
                    VStack(alignment: .leading, spacing: 8) {
                        Text(ownerName(owner)).font(.system(size: scaled(14), weight: .semibold)).foregroundStyle(Theme.secondary).padding(.leading, 6)
                        SettingsCard {
                            ForEach(Array(designs.filter { $0.owner == owner }.enumerated()), id: \.element.id) { index, design in
                                if index > 0 { CardDivider() }
                                HStack(spacing: 12) {
                                    Button { previewing = design } label: {
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(design.name).font(.system(size: scaled(16)))
                                            Text(design.description.isEmpty ? (design.app ?? "") : design.description)
                                                .font(.system(size: scaled(13))).foregroundStyle(Theme.secondary)
                                                .multilineTextAlignment(.leading)
                                        }
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                    Toggle("", isOn: Binding(get: { !design.off }, set: { on in change(design, off: !on) }))
                                        .labelsHidden()
                                        .accessibilityLabel("\(design.name) on")
                                }
                                .padding(14)
                                .contextMenu {
                                    Button("Delete", systemImage: "trash", role: .destructive) { deleting = design }
                                }
                            }
                        }
                    }
                }
            }
            .padding(16)
        }
        .foregroundStyle(Theme.primary)
        .background(Theme.surface)
        .toolbar(.hidden, for: .navigationBar)
        .task { await load() }
        .sheet(item: $previewing) { design in
            NavigationStack {
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        if let card = design.preview {
                            RichCardView(card: card, answered: nil, perform: { _, _ in })
                                .allowsHitTesting(false)
                        } else {
                            Text("No preview was saved with this design.").foregroundStyle(Theme.secondary)
                        }
                        Text("A preview with sample data. Buttons don't do anything here.")
                            .font(.system(size: scaled(13))).foregroundStyle(Theme.secondary)
                        Button("Delete Design", role: .destructive) { previewing = nil; deleting = design }
                            .padding(.top, 8)
                    }
                    .padding(16)
                }
                .background(Theme.background)
                .navigationTitle(design.name)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { previewing = nil } } }
            }
            .environment(AppStore.shared)
        }
        .sheet(isPresented: $showNew) { NewCardDesignView().environment(store) }
        .alert("Delete \(deleting?.name ?? "")?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } })) {
            Button("Delete", role: .destructive) { if let design = deleting { remove(design) } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Cards already in your chats stay as they are. The bot can make the design again if you ask.")
        }
    }

    private func load() async {
        guard let api = store.bridgeAPI else { return }
        do {
            designs = try await api.cardDesigns()
            errorText = nil
        } catch {
            errorText = AppStore.friendly(error)
        }
        loaded = true
    }

    private func change(_ design: HermesAPI.CardDesign, off: Bool) {
        Task {
            do { designs = try await store.bridgeAPI?.changeCardDesign(design, off: off) ?? designs } catch { errorText = AppStore.friendly(error) }
        }
    }

    private func remove(_ design: HermesAPI.CardDesign) {
        Task {
            do { designs = try await store.bridgeAPI?.changeCardDesign(design, remove: true) ?? designs } catch { errorText = AppStore.friendly(error) }
        }
    }
}

/// Picks a bot and an idea, then opens that bot's chat with the request written out, for the user to send.
struct NewCardDesignView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var bot: String?
    @State private var idea = ""

    static let ideas = ["My sales pipeline", "Overdue tasks in Notion", "Today's meetings and what needs me",
                        "A deploy in progress", "This week's spending", "My workout today"]

    private var bots: [Bot] {
        var seen = Set<String>()
        return store.bots.filter { $0.usesBotChat && seen.insert($0.profile).inserted }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Text("Which bot should make it?").font(.system(size: scaled(15), weight: .semibold))
                    WrapLayout(spacing: 8) {
                        ForEach(bots) { candidate in
                            Button { bot = candidate.profile } label: {
                                HStack(spacing: 6) {
                                    BotFace(bot: candidate, size: 22)
                                    Text(candidate.name).font(.system(size: scaled(15)))
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(bot == candidate.profile ? Theme.pill.opacity(0.2) : Theme.fill, in: Capsule())
                                .overlay(Capsule().stroke(bot == candidate.profile ? Theme.primary : .clear, lineWidth: 1))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    Text("A card for…").font(.system(size: scaled(15), weight: .semibold))
                    TextField("What you check often", text: $idea, axis: .vertical)
                        .lineLimit(1...3)
                        .padding(12)
                        .background(Theme.fill, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    WrapLayout(spacing: 8) {
                        ForEach(Self.ideas, id: \.self) { example in
                            Button { idea = example } label: {
                                Text(example).font(.system(size: scaled(14)))
                                    .padding(.horizontal, 10).padding(.vertical, 6)
                                    .background(Theme.fill, in: Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    Text("The bot designs it, shows you a preview with your real data, and uses it from then on. Ask it to change anything.")
                        .font(.system(size: scaled(13))).foregroundStyle(Theme.secondary)
                }
                .padding(16)
            }
            .foregroundStyle(Theme.primary)
            .background(Theme.surface)
            .navigationTitle("New Design")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Open Chat") {
                        guard let bot else { return }
                        let typed = idea.trimmingCharacters(in: .whitespacesAndNewlines)
                        let what = typed.prefix(1).lowercased() + typed.dropFirst()
                        store.pendingDraft = PendingAsk(profile: bot, text: "Make me a card design for \(what.isEmpty ? "something I check often" : what). "
                            + "Read the card-designs skill first, show me a preview with my real data, and tell me how to ask for it.")
                        store.pendingProfile = bot
                        dismiss()
                    }
                    .disabled(bot == nil || idea.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .onAppear { if bot == nil { bot = bots.first?.profile } }
        }
    }
}

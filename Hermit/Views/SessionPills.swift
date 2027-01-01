import SwiftUI

/// Which chats show their session pills. Archiving uses Hermes's own flag, so it's the same on every device
/// and in Desktop.
enum SessionPills {
    /// What was last chosen in the chat's menu, or nil if it never was.
    static func choice(_ bot: Bot) -> Bool? { UserDefaults.standard.object(forKey: "sessionPills.\(bot.id)") as? Bool }
    /// The choice always wins. Until one is made, the pills show while away from the Bot Chat, as the way back.
    static func shows(_ bot: Bot, choice: Bool?) -> Bool { choice ?? (bot.pickedSession == true) }
    static func set(_ on: Bool, bot: Bot) { UserDefaults.standard.set(on, forKey: "sessionPills.\(bot.id)") }

    /// Archives Hermes's copy of each session archived on this phone before the flag was used, then forgets them.
    static func moveLocalArchive(profile: String, api: HermesAPI) async {
        let key = "archivedSessions.\(profile)"
        guard let ids = UserDefaults.standard.stringArray(forKey: key), !ids.isEmpty else { return }
        var left: [String] = []
        for id in ids where (try? await api.setArchived(session: id, true)) == nil { left.append(id) }
        if left.isEmpty { UserDefaults.standard.removeObject(forKey: key) } else { UserDefaults.standard.set(left, forKey: key) }
    }

    /// How many recent sessions get a pill. The rest are a tap on More away.
    static let shown = 3

    /// A pill's words: the session's title, unless it's only the bot's name, then its first message.
    static func label(_ session: SessionInfo, bot: Bot) -> String {
        if let title = session.title?.trimmingCharacters(in: .whitespaces), !title.isEmpty,
           title != bot.name, title != "Bot Chat" { return title }
        if let preview = session.preview?.trimmingCharacters(in: .whitespacesAndNewlines), !preview.isEmpty { return preview }
        return "Untitled"
    }

    /// Short enough for a pill that fits its words. A width cap let every pill stretch to the cap.
    static func short(_ label: String) -> String {
        label.count > 20 ? label.prefix(19).trimmingCharacters(in: .whitespaces) + "…" : label
    }

    /// The sessions worth listing, newest first: not archived, not a routine's run, not the Bot Chat (which
    /// has its own pill), and not empty. The open one always stays.
    static func candidates(_ all: [SessionInfo], bot: Bot, botChat: String?, archived: Set<String>) -> [SessionInfo] {
        let current = bot.followsBotChat ? nil : bot.sessionId
        return all.filter { session in
            if session.id == current { return true }
            if isBotChat(session, botChat: botChat) { return false }
            if archived.contains(session.id) || session.source == "cron" { return false }
            return (session.messageCount ?? 1) > 0
        }
        .sorted { ($0.lastActive ?? $0.startedAt ?? 0) > ($1.lastActive ?? $1.startedAt ?? 0) }
    }

    static func isBotChat(_ session: SessionInfo, botChat: String?) -> Bool {
        session.id == botChat || session.title == "Bot Chat"
    }

    /// The few newest of the candidates, with the open one swapped in for the last if it's older.
    static func pick(_ all: [SessionInfo], bot: Bot, botChat: String?, archived: Set<String>) -> [SessionInfo] {
        let current = bot.followsBotChat ? nil : bot.sessionId
        let kept = candidates(all, bot: bot, botChat: botChat, archived: archived)
        var pills = Array(kept.prefix(shown))
        if let current, !pills.contains(where: { $0.id == current }), let open = kept.first(where: { $0.id == current }) {
            pills[pills.count - 1] = open
        }
        return pills
    }
}

/// A row of pills under the status bar: the Bot Chat, this profile's newest sessions, New, and More.
struct SessionPillRow: View {
    let chat: ChatModel
    let showAll: () -> Void
    @Environment(AppStore.self) private var store
    @State private var sessions: [SessionInfo] = []
    @State private var archived: Set<String> = []
    /// The row's width, so pills that fit sit in the middle and a longer row still scrolls from the start.
    @State private var width: CGFloat = 0
    @State private var showList = false

    private var bot: Bot { chat.bot }
    private var pills: [SessionInfo] {
        SessionPills.pick(sessions, bot: bot, botChat: store.botChatIds[bot.profile], archived: archived)
    }

    var body: some View {
        ScrollViewReader { reader in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    if bot.usesBotChat {
                        pill("Bot Chat", face: true, selected: bot.followsBotChat, id: "botchat") { chat.open(session: nil) }
                    }
                    ForEach(pills, id: \.id) { session in
                        pill(SessionPills.short(SessionPills.label(session, bot: bot)), selected: !bot.followsBotChat && session.id == bot.sessionId,
                             id: session.id) { chat.open(session: session.id) }
                            .contextMenu {
                                Button("Archive", systemImage: "archivebox") { archive(session.id) }
                                Button("All Sessions", systemImage: "list.bullet") { showList = true }
                            }
                    }
                    // A new chat that hasn't sent anything yet has no session, so New is the one showing.
                    pill("New", symbol: "plus", selected: bot.sessionId == nil && !bot.followsBotChat, id: "new") {
                        chat.startNewConversation()
                    }
                    if hasMore {
                        pill("More", symbol: "ellipsis", selected: false, id: "more") { showList = true }
                    }
                }
                .padding(.horizontal, Theme.gutter)
                .frame(minWidth: width)
            }
            .scrollClipDisabled()
            .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            .onChange(of: bot.sessionId) { _, id in
                withAnimation { reader.scrollTo(bot.followsBotChat ? "botchat" : (id ?? "new"), anchor: .center) }
            }
        }
        // While a turn runs, another session can open once the Mac has it. The turn finishes where it was.
        .disabled(!chat.canSwitch)
        .opacity(chat.canSwitch ? 1 : 0.6)
        .task(id: bot.sessionId) { await load() }
        .sheet(isPresented: $showList, onDismiss: { Task { await load() } }) {
            SessionListSheet(chat: chat, sessions: sessions, showAll: showAll).environment(store)
        }
    }

    /// More shows when the list has older sessions than the pills. Archived ones are a long-press away.
    private var hasMore: Bool {
        SessionPills.candidates(sessions, bot: bot, botChat: store.botChatIds[bot.profile], archived: archived).count > pills.count
    }

    /// `face` shows the bot's face in place of the words, which stay as the spoken label.
    private func pill(_ text: String, symbol: String? = nil, face: Bool = false, selected: Bool, id: String,
                      action: @escaping () -> Void) -> some View {
        Button {
            guard !selected else { return }
            Haptics.tap()
            action()
        } label: {
            HStack(spacing: 5) {
                if face {
                    BotFace(bot: bot, size: scaledHeight(24))
                } else {
                    if let symbol { Image(systemName: symbol).font(.system(size: scaled(11), weight: .bold)) }
                    Text(text).font(.system(size: scaled(13), weight: .medium)).lineLimit(1)
                }
            }
            .foregroundStyle(selected ? Theme.pillText : Theme.primary)
            .padding(.horizontal, face ? 8 : 12)
            .fixedSize()
            .frame(height: scaledHeight(30))
            .background { if selected { Capsule().fill(Theme.pill) } }
            .glass(Capsule())
        }
        .buttonStyle(.plain)
        .id(id)
        .accessibilityLabel(text)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func load() async {
        guard !store.isDemo, let api = store.api(for: bot.profile) else { return }
        await SessionPills.moveLocalArchive(profile: bot.profile, api: api)
        guard let list = try? await api.allSessions(limit: 100) else { return }
        sessions = list
        // Hermes leaves archived sessions out of the list, so those archived here are now just gone.
        archived = []
    }

    private func archive(_ id: String) {
        Haptics.tap()
        withAnimation { archived.insert(id) }
        Task {
            // Put back if Hermes didn't take it.
            if (try? await store.api(for: bot.profile)?.setArchived(session: id, true)) == nil {
                withAnimation { _ = archived.remove(id) }
            }
        }
        // Archiving the open session leaves it for the Bot Chat, or a new chat in a side chat.
        if id == bot.sessionId, !bot.followsBotChat {
            if bot.usesBotChat { chat.open(session: nil) } else { chat.startNewConversation() }
        }
    }
}

/// Every session the pills could show, opened from More: tap to continue one here, swipe to archive.
/// Archived ones, from Hermes's own flag, wait at the bottom. Routine runs are in All Conversations.
struct SessionListSheet: View {
    let chat: ChatModel
    let showAll: () -> Void
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var live: [SessionInfo]
    @State private var archived: [SessionInfo] = []

    init(chat: ChatModel, sessions: [SessionInfo], showAll: @escaping () -> Void) {
        self.chat = chat
        self.showAll = showAll
        _live = State(initialValue: sessions)
    }

    private var bot: Bot { chat.bot }
    private var listed: [SessionInfo] {
        SessionPills.candidates(live, bot: bot, botChat: store.botChatIds[bot.profile], archived: [])
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    if bot.usesBotChat {
                        Button { open(nil) } label: {
                            HStack(spacing: 12) {
                                BotFace(bot: bot, size: 26)
                                Text("Bot Chat").font(.system(size: scaled(17)))
                                Spacer()
                                if bot.followsBotChat { Image(systemName: "checkmark").foregroundStyle(Theme.secondary) }
                            }
                            .foregroundStyle(Theme.primary)
                        }
                    }
                    ForEach(listed, id: \.id) { session in
                        row(session)
                            .swipeActions {
                                Button { setArchived(session, true) } label: { Label("Archive", systemImage: "archivebox") }
                                    .tint(.indigo)
                            }
                    }
                }
                if !archived.isEmpty {
                    Section("Archived") {
                        ForEach(archived, id: \.id) { session in
                            row(session)
                                .swipeActions {
                                    Button { setArchived(session, false) } label: { Label("Unarchive", systemImage: "tray.and.arrow.up") }
                                        .tint(.blue)
                                }
                        }
                    }
                }
                Section {
                    Button("All Conversations") {
                        dismiss()
                        showAll()
                    }
                } footer: {
                    Text("Routine runs are in All Conversations.")
                }
            }
            .navigationTitle("Sessions")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } }
                ToolbarItem(placement: .primaryAction) {
                    Button("New", systemImage: "square.and.pencil") {
                        chat.startNewConversation()
                        dismiss()
                    }
                }
            }
        }
        .task {
            // An older bridge can't list them, so the section just doesn't show.
            archived = (try? await store.api(for: bot.profile)?.archivedSessions()) ?? []
        }
    }

    private func row(_ session: SessionInfo) -> some View {
        Button { open(session.id) } label: {
            HStack(alignment: .firstTextBaseline) {
                Text(SessionPills.label(session, bot: bot)).font(.system(size: scaled(17))).lineLimit(1)
                Spacer(minLength: 8)
                if !bot.followsBotChat, session.id == bot.sessionId {
                    Image(systemName: "checkmark").foregroundStyle(Theme.secondary)
                } else if let stamp = session.lastActive ?? session.startedAt {
                    Text(Date(timeIntervalSince1970: stamp).listLabel)
                        .font(.system(size: scaled(14))).foregroundStyle(Theme.tertiary)
                }
            }
            .foregroundStyle(Theme.primary)
        }
    }

    private func open(_ session: String?) {
        Haptics.tap()
        chat.open(session: session)
        dismiss()
    }

    /// Moved between the two sections at once, and back if Hermes didn't take it.
    private func setArchived(_ session: SessionInfo, _ on: Bool) {
        Haptics.tap()
        move(session, archiving: on)
        // Archiving the open session leaves it for the Bot Chat, or a new chat in a side chat.
        if on, session.id == bot.sessionId, !bot.followsBotChat {
            if bot.usesBotChat { chat.open(session: nil) } else { chat.startNewConversation() }
        }
        Task {
            if (try? await store.api(for: bot.profile)?.setArchived(session: session.id, on)) == nil {
                move(session, archiving: !on)
            }
        }
    }

    private func move(_ session: SessionInfo, archiving: Bool) {
        withAnimation {
            live.removeAll { $0.id == session.id }
            archived.removeAll { $0.id == session.id }
            if archiving { archived.insert(session, at: 0) } else { live.insert(session, at: 0) }
        }
    }
}

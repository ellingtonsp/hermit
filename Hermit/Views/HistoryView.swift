import SwiftUI

/// Every conversation this profile has had, on any surface.
struct HistoryView: View {
    let bot: Bot
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var sessions: [SessionInfo] = []
    @State private var loading = true
    @State private var errorText: String?
    @State private var search = ""

    private var visible: [SessionInfo] {
        guard !search.isEmpty else { return sessions }
        return sessions.filter {
            ($0.title ?? "").localizedCaseInsensitiveContains(search)
                || ($0.preview ?? "").localizedCaseInsensitiveContains(search)
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 14) {
                        GlassCircleButton(systemName: "xmark", label: "Close") { dismiss() }
                        Text("All Conversations").font(.system(size: scaled(19)))
                    }
                    .padding(.bottom, 12)
                    if loading { ProgressView().frame(maxWidth: .infinity).padding(.top, 40) }
                    if let errorText { Text(errorText).font(.system(size: scaled(13))).foregroundStyle(Theme.danger) }
                    if !loading, errorText == nil, visible.isEmpty {
                        Text(search.isEmpty ? "No conversations yet" : "No conversations match “\(search)”")
                            .font(.system(size: scaled(15))).foregroundStyle(Theme.secondary)
                            .frame(maxWidth: .infinity).padding(.top, 40)
                    }
                    ForEach(visible, id: \.id) { session in
                        NavigationLink {
                            TranscriptView(bot: bot, session: session)
                        } label: {
                            SessionRow(session: session)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(16)
            }
            .foregroundStyle(Theme.primary)
            .background(Theme.surface)
            .toolbar(.hidden, for: .navigationBar)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                HStack(spacing: 10) {
                    Image(systemName: "magnifyingglass")
                    TextField("Search conversations", text: $search).autocorrectionDisabled()
                }
                .padding(.horizontal, 16)
                .frame(height: 50)
                .glass(Capsule())
                .padding(.horizontal, 24)
                .padding(.bottom, 6)
            }
        }
        .presentationCornerRadius(40)
        .task { await load() }
    }

    private func load() async {
        defer { loading = false }
        do {
            sessions = try await store.api(for: bot.profile)?.allSessions(limit: 100) ?? []
        } catch {
            errorText = AppStore.friendly(error)
        }
    }
}

private struct SessionRow: View {
    let session: SessionInfo

    private var sourceLabel: String { SearchHit.sourceName(session.source) }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(session.title?.isEmpty == false ? session.title! : (session.preview ?? "Untitled"))
                    .font(.system(size: scaled(17)))
                    .lineLimit(1)
                Spacer(minLength: 8)
                if let stamp = session.lastActive ?? session.startedAt {
                    Text(Date(timeIntervalSince1970: stamp).listLabel)
                        .font(.system(size: scaled(13)))
                        .foregroundStyle(Theme.tertiary)
                }
            }
            Text(sourceLabel).font(.system(size: scaled(14))).foregroundStyle(Theme.secondary)
        }
        .padding(.vertical, 11)
        .contentShape(Rectangle())
    }
}

/// A read-only view, because other surfaces own these conversations.
private struct TranscriptView: View {
    let bot: Bot
    let session: SessionInfo
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var lines: [ChatLine] = []
    @State private var loading = true
    @State private var errorText: String?

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 14) {
                GlassCircleButton(systemName: "chevron.left", label: "Back") { dismiss() }
                if loading { ProgressView().frame(maxWidth: .infinity).padding(.top, 40) }
                if let errorText {
                    VStack(spacing: 14) {
                        Text(errorText).font(.system(size: scaled(15))).foregroundStyle(Theme.secondary).multilineTextAlignment(.center)
                        Button("Try Again") { Task { await load() } }.font(.system(size: scaled(15), weight: .semibold))
                    }
                    .frame(maxWidth: .infinity).padding(.top, 40).padding(.horizontal, 20)
                } else if !loading, lines.isEmpty {
                    Text("Nothing was said here").font(.system(size: scaled(15))).foregroundStyle(Theme.secondary)
                        .frame(maxWidth: .infinity).padding(.top, 40)
                }
                ForEach(lines) { line in
                    switch line.kind {
                    case .user(let text):
                        HStack {
                            Spacer(minLength: 48)
                            Text(text)
                                .padding(.horizontal, 16)
                                .padding(.vertical, 11)
                                .background(Theme.userBubble, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                        }
                    case .assistant(let text):
                        MarkdownText(text: text)
                            .environment(\.fileBot, bot)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 13)
                            .background(Theme.background, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                    case .card(let card):
                        RichCardView(card: RichCard(app: card.app, title: card.title, subtitle: card.subtitle,
                                                    fields: card.fields, body: card.body, url: card.url),
                                     answered: nil) { _, _ in }
                    case .time(let date):
                        Text(date.separatorLabel)
                            .font(.system(size: scaled(14)))
                            .foregroundStyle(Theme.tertiary)
                            .frame(maxWidth: .infinity)
                    case .handoff(let handoff):
                        HandoffRow(handoff: handoff)
                    case .attachments(let files):
                        AttachmentStack(files: files, bot: bot)
                    case .growth(let note):
                        GrowthRow(note: note)
                    case .call(let record):
                        CallRow(record: record)
                    case .helper(let id, let goal):
                        HelperRow(bot: bot, id: id, goal: goal)
                    case .answered(let title):
                        Text("↳ \(title)").font(.system(size: scaled(13))).foregroundStyle(Theme.tertiary)
                            .frame(maxWidth: .infinity, alignment: .trailing)
                    }
                }
            }
            .padding(14)
        }
        .foregroundStyle(Theme.primary)
        .background(Theme.surface)
        .toolbar(.hidden, for: .navigationBar)
        .task { await load() }
    }

    private func load() async {
        loading = true
        errorText = nil
        defer { loading = false }
        do {
            guard let api = store.api(for: bot.profile) else { throw APIError(status: 0, message: "Connect to Hermes first.") }
            lines = ChatModel.buildLines(try await api.messages(session: session.id))
        } catch {
            guard !Task.isCancelled else { return }
            errorText = AppStore.friendly(error)
        }
    }
}

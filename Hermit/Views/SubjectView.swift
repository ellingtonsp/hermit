import SwiftUI

/// Everything about one subject, newest first: what still waits on you, then the cards from every bot, and what
/// Tidings noticed. Tapping a card opens its chat at that card.
struct SubjectView: View {
    let name: String
    /// The area it was opened from, inside that area's drawer: the way back is to it, by name.
    var back: String? = nil
    /// The area's colour, for the page's wash and labels.
    var tint: Color? = nil
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.inColumn) private var inColumn
    @State private var page: SubjectPage?

    /// Starts from the page as last loaded, so it shows at once and then updates.
    init(name: String, back: String? = nil, tint: Color? = nil) {
        self.name = name
        self.back = back
        self.tint = tint
        _page = State(initialValue: PageCache.value(PageCache.subject(name)))
    }
    @State private var problem: String?
    @State private var addingLink = false
    @State private var newLink = ""
    @State private var namingType = false
    @State private var newType = ""
    @State private var nudging = false
    @Environment(\.openURL) private var openURL

    private var items: [SubjectPage.Item] { page?.items ?? [] }

    /// The bots to offer for a nudge: the ones that wrote most about it, then the rest of its area's.
    private var nudgeBots: [String] {
        let counts = Dictionary(items.compactMap(\.profile).map { ($0, 1) }, uniquingKeysWith: +)
        let writers = counts.sorted { $0.value > $1.value }.map(\.key)
        let list: ProjectList? = PageCache.value(PageCache.projects)
        let area = list?.areas?.first { $0.slug == page?.area }
        var seen = Set<String>()
        return (writers + (area?.bots ?? [])).filter { seen.insert($0).inserted }
    }
    private var waiting: [SubjectPage.Item] { items.filter { $0.waiting == true } }
    private var rest: [SubjectPage.Item] { items.filter { $0.waiting != true } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                if let back {
                    Button { dismiss() } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "chevron.left").font(.system(size: scaled(14), weight: .semibold))
                            Text(back).font(.system(size: scaled(15), weight: .medium))
                        }
                        .foregroundStyle(accent)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Back to \(back)")
                }
                HStack(spacing: 14) {
                    if back == nil {
                        if !inColumn { GlassCircleButton(systemName: "xmark", label: "Close") { dismiss() } }
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(page?.subject ?? name).font(.system(size: scaled(19), weight: .semibold))
                        if let page {
                            Text(summary(page)).font(.system(size: scaled(13))).foregroundStyle(Theme.secondary)
                        }
                    }
                    Spacer(minLength: 0)
                    if page != nil {
                        GlassCircleButton(systemName: "bubble.left.and.text.bubble.right", label: "Ask a bot") { nudging = true }
                    }
                    if let page, let areas = page.areas, !areas.isEmpty { areaMenu(page, areas) } else if page != nil { typeMenu }
                }
                if page == nil, problem == nil {
                    ProgressView().frame(maxWidth: .infinity).padding(.top, 60)
                } else if let problem {
                    Text(problem).foregroundStyle(Theme.secondary).padding(.top, 40)
                } else if items.isEmpty, page?.talk?.isEmpty != false {
                    Text("Nothing else is about \(name) yet.").foregroundStyle(Theme.secondary)
                        .frame(maxWidth: .infinity).padding(.top, 60)
                }
                if let outcome = page?.outcome, !outcome.isEmpty {
                    Text(outcome).font(.system(size: scaled(16))).padding(.horizontal, 4)
                }
                if let record = page?.record { recordView(record) }
                if let page, let brief = page.brief {
                    if let record = page.record { behindView(brief.behind ?? [], record) }
                    // Information, Decisions, Actions: what the page is for. Cards are the record below.
                    // What waits on you, as the real cards to act on, swiped through.
                    DecisionDeck(title: "Waiting on you", tint: accent, cards: waiting.compactMap { item in
                        guard let profile = item.profile, let message = item.message else { return nil }
                        return DeckCard(profile: profile, session: item.session, message: message, title: item.title,
                                        card: item.card)
                    }) { card in openDeck(card) }
                    briefView(brief)
                    actionsView(brief)
                    sourcesSection
                    talkSection
                    if !rest.isEmpty { section("Cards", rest) }
                } else {
                    if let page, page.summary != nil || page.summarizing == true || page.suggested_type != nil {
                        standing(page)
                    }
                    if !waiting.isEmpty { section("Waiting on you", waiting) }
                    if page != nil { sourcesSection }
                    talkSection
                    if !rest.isEmpty { section(waiting.isEmpty ? nil : "Everything else", rest) }
                }
            }
            .padding(16)
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
        }
        .foregroundStyle(Theme.primary)
        .background(alignment: .top) { AreaBackdrop(tint: accent) }
        .environment(\.shownProject, page?.subject ?? name)
        .background(Theme.surface)
        .presentationCornerRadius(40)
        .task { await load() }
        // A summary being written arrives a few seconds later.
        .task(id: page?.summarizing == true) {
            guard page?.summarizing == true else { return }
            for _ in 0..<6 where !Task.isCancelled && page?.summarizing == true {
                try? await Task.sleep(for: .seconds(5))
                await load()
            }
        }
        .sheet(isPresented: $nudging) {
            NudgeSheet(project: page?.subject ?? name, area: nil, suggested: nudgeBots) { bot in
                dismiss()
                store.pendingChat = bot
            }
            .environment(store)
        }
        .alert("New project type", isPresented: $namingType) {
            TextField("Deal, Trip, Launch…", text: $newType)
            Button("Cancel", role: .cancel) {}
            Button("Create") {
                let name = newType.trimmingCharacters(in: .whitespacesAndNewlines)
                if !name.isEmpty { change(.type(name)) }
            }
        } message: {
            Text("Then choose its key apps: where projects of this type mostly live.")
        }
        .alert("Add a link", isPresented: $addingLink) {
            TextField("https://", text: $newLink).keyboardType(.URL).textInputAutocapitalization(.never)
            Button("Cancel", role: .cancel) {}
            Button("Add") { addLink() }
        } message: {
            Text("A page, a document or anything else \(name) is about.")
        }
    }

    private var accent: Color { tint ?? Theme.secondary }

    // MARK: Record

    /// The project's row in its source of truth, as a bot last read it: its stage, then its other fields. Never
    /// written by Hermit, only copied, and tapping opens the row itself.
    private func recordView(_ record: SubjectPage.Record) -> some View {
        let app = record.url.map { $0.contains("notion") ? "Notion" : $0.contains("linear") ? "Linear" : record.source } ?? record.source
        return Button {
            if let link = record.link { Haptics.tap(); openURL(link) }
        } label: {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    AppTile(app: app, url: record.url, size: 20)
                    Text(record.source.uppercased()).font(.system(size: scaled(12), weight: .bold)).tracking(0.6)
                        .foregroundStyle(accent)
                    Spacer()
                    if record.link != nil {
                        Image(systemName: "arrow.up.right").font(.system(size: scaled(11), weight: .bold)).foregroundStyle(Theme.tertiary)
                    }
                }
                if record.url != nil {
                    Text(record.stage ?? "No status in the row")
                        .font(.system(size: scaled(22), weight: .semibold))
                        .foregroundStyle(record.stage == nil ? Theme.secondary : Theme.primary)
                    if !record.details.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            ForEach(record.details, id: \.self) { field in
                                HStack(alignment: .firstTextBaseline, spacing: 10) {
                                    Text(field.label).font(.system(size: scaled(13))).foregroundStyle(Theme.secondary)
                                        .frame(width: 104, alignment: .leading)
                                    Text(field.value).font(.system(size: scaled(14))).lineLimit(4)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                        }
                    }
                }
                HStack(spacing: 6) {
                    if record.reading == true { ProgressView().controlSize(.mini) }
                    Text(recordNote(record)).font(.system(size: scaled(12))).foregroundStyle(Theme.tertiary)
                }
            }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.background, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(accent.opacity(0.35)))
            .shadow(color: .black.opacity(0.06), radius: 12, y: 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(record.link == nil)
        .overlay(alignment: .topTrailing) {
            HelpButton(topic: Help.record).padding(.top, 13).padding(.trailing, 42)
        }
        .accessibilityLabel("\(record.source): \(record.stage ?? "no status"). \(recordNote(record))")
    }

    private func recordNote(_ record: SubjectPage.Record) -> String {
        if let checked = record.checked {
            let when = Date(timeIntervalSince1970: checked).formatted(.relative(presentation: .named))
            return record.reading == true ? "Read \(when), reading again" : "Read from the row \(when)"
        }
        if record.missing != nil { return "No row in \(record.source) for this project" }
        return record.reading == true ? "Reading its row in \(record.source)" : "Not read from \(record.source) yet"
    }

    /// Where newer mail or cards show the row is out of date: each a change for you to approve.
    @ViewBuilder private func behindView(_ behind: [SubjectPage.Brief.Behind], _ record: SubjectPage.Record) -> some View {
        if !behind.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                SectionLabel(text: "\(record.source) is behind", tint: accent, symbol: "arrow.triangle.2.circlepath", help: Help.behind)
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(behind, id: \.self) { item in
                        VStack(alignment: .leading, spacing: 5) {
                            Text(item.field).font(.system(size: scaled(12), weight: .semibold)).foregroundStyle(Theme.tertiary)
                            HStack(alignment: .firstTextBaseline, spacing: 6) {
                                if !item.record.isEmpty {
                                    Text(item.record).strikethrough().foregroundStyle(Theme.secondary)
                                    Image(systemName: "arrow.right").font(.system(size: scaled(11), weight: .bold)).foregroundStyle(accent)
                                }
                                Text(item.now).fontWeight(.semibold)
                            }
                            .font(.system(size: scaled(15)))
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 6) { ForEach(item.evidence, id: \.self) { evidenceChip($0) } }
                            }
                        }
                    }
                    Text(areaPrepares ? "Its bot prepares each change as a card to approve. Nothing changes in \(record.source) until you do."
                                      : "Turn on Prepare drafts and updates for this area to get each change as a card to approve.")
                        .font(.system(size: scaled(12))).foregroundStyle(Theme.tertiary)
                }
                .padding(18)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(accent.opacity(0.08), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(accent.opacity(0.3)))
            }
        }
    }

    private var areaPrepares: Bool {
        page?.areas?.first { $0.slug == page?.area }?.prepares == true
    }

    // MARK: Brief

    private func briefView(_ brief: SubjectPage.Brief) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionLabel(text: "Where it stands", tint: accent, symbol: "scope", help: Help.standing).padding(.leading, -6)
            if let line = brief.line, !line.isEmpty {
                Text(line).font(.system(size: scaled(17), weight: .medium)).fixedSize(horizontal: false, vertical: true)
            } else if page?.summarizing == true {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("Checking mail and cards").foregroundStyle(Theme.secondary)
                }
                .font(.system(size: scaled(14)))
            }
            ForEach(brief.information ?? [], id: \.self) { item in
                briefItem(item, symbol: "circle.fill", small: true)
            }
            if let at = brief.at {
                Text("Checked against mail \(Date(timeIntervalSince1970: at).formatted(.relative(presentation: .named)))")
                    .font(.system(size: scaled(12))).foregroundStyle(Theme.tertiary)
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.background, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(Theme.hairline))
        .shadow(color: .black.opacity(0.06), radius: 12, y: 4)
    }

    /// Open actions: yours first, then theirs, then the bots'.
    @ViewBuilder private func actionsView(_ brief: SubjectPage.Brief) -> some View {
        let actions = brief.actions ?? []
        if !actions.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                SectionLabel(text: "Actions", tint: accent, symbol: "checklist", help: Help.actions)
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(["you", "them", "bot"], id: \.self) { who in
                        ForEach(actions.filter { ($0.who ?? "you") == who }, id: \.self) { item in
                            briefItem(item, symbol: who == "you" ? "person.fill" : who == "them" ? "hourglass" : "sparkles",
                                      label: who == "you" ? "You" : who == "them" ? "Waiting on them" : "A bot")
                        }
                    }
                }
                .padding(18)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.background, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(Theme.hairline))
                .shadow(color: .black.opacity(0.06), radius: 12, y: 4)
            }
        }
    }

    /// One fact or action, with what it rests on. Holding it says it's wrong.
    private func briefItem(_ item: SubjectPage.Brief.Item, symbol: String, label: String? = nil, small: Bool = false) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: symbol).font(.system(size: scaled(small ? 6 : 12), weight: .bold))
                .foregroundStyle(label == "You" || small ? accent : Theme.tertiary)
                .frame(width: 18, height: small ? 20 : nil).padding(.top, small ? 0 : 2)
            VStack(alignment: .leading, spacing: 5) {
                if let label {
                    Text(label).font(.system(size: scaled(12), weight: .semibold))
                        .foregroundStyle(label == "You" ? accent : Theme.tertiary)
                }
                Text(item.text).font(.system(size: scaled(15))).fixedSize(horizontal: false, vertical: true)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(item.evidence, id: \.self) { evidence in evidenceChip(evidence) }
                    }
                }
            }
        }
        .contextMenu {
            Button("This is wrong", systemImage: "exclamationmark.bubble") { wrong(item) }
        }
    }

    private func evidenceChip(_ evidence: SubjectPage.Brief.Evidence) -> some View {
        Button {
            Haptics.tap()
            if evidence.kind == "mail", let url = evidence.url.flatMap(URL.init(string:)) {
                // Through the app's own links, so it reaches Gmail; a plain open was filtered out.
                TidingsOpen.open(url)
            } else if evidence.kind == "record", let url = evidence.url.flatMap(URL.init(string:)) {
                openURL(url)
            } else if let profile = evidence.profile, let message = evidence.message,
                      let bot = store.bots.first(where: { $0.profile == profile }) {
                dismiss()
                store.pendingJump = .init(profile: bot.profile, message: message)
                if let session = evidence.session, session != bot.sessionId { store.pendingSession = session }
                store.pendingChat = bot
            }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: evidence.kind == "mail" ? (evidence.sent == true ? "paperplane" : "envelope")
                      : evidence.kind == "record" ? "tablecells" : "bubble.left")
                    .font(.system(size: scaled(10), weight: .semibold))
                Text(evidence.title).lineLimit(1)
                Text(Date(timeIntervalSince1970: evidence.at).formatted(.dateTime.month(.abbreviated).day()))
                    .foregroundStyle(Theme.tertiary)
                // Mail leaves the app for Gmail; a card opens its chat.
                Image(systemName: evidence.kind == "card" ? "chevron.right" : "arrow.up.right")
                    .font(.system(size: scaled(9), weight: .bold)).foregroundStyle(Theme.tertiary)
            }
            .font(.system(size: scaled(12), weight: .medium))
            .foregroundStyle(Theme.secondary)
            .padding(.horizontal, 9).frame(height: 24)
            .background(Theme.fill, in: Capsule())
            .frame(maxWidth: 240, alignment: .leading)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(evidence.kind == "mail" ? "Mail, opens Gmail" : evidence.kind == "record" ? "Record, opens it" : "Card, opens its chat"): \(evidence.title)")
    }

    private func openDeck(_ card: DeckCard) {
        guard let bot = store.bots.first(where: { $0.profile == card.profile }) else { return }
        Haptics.step()
        dismiss()
        store.pendingJump = .init(profile: bot.profile, message: card.message)
        if let session = card.session, session != bot.sessionId { store.pendingSession = session }
        store.pendingChat = bot
    }

    private func wrong(_ item: SubjectPage.Brief.Item) {
        Haptics.step()
        guard let api = store.bridgeAPI else { return }
        Task {
            try? await api.wrongBriefItem(project: page?.subject ?? name, text: item.text)
            await load()
        }
    }

    // MARK: Where it stands

    private func standing(_ page: SubjectPage) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if let summary = page.summary {
                Text(summary).font(.system(size: scaled(16))).fixedSize(horizontal: false, vertical: true)
            } else if page.summarizing == true {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("Reading its cards").foregroundStyle(Theme.secondary)
                }
                .font(.system(size: scaled(14)))
            }
            if let guess = page.suggested_type {
                Button {
                    change(.type(guess))
                } label: {
                    HStack(spacing: 6) {
                        Text("Looks like a \(guess)")
                        Text("Set").fontWeight(.semibold)
                    }
                    .font(.system(size: scaled(13)))
                    .foregroundStyle(Theme.secondary)
                    .padding(.horizontal, 12)
                    .frame(height: 30)
                    .background(Theme.fill, in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Set its type to \(guess)")
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.surfaceRaised, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(Theme.hairline))
    }

    // MARK: Area and stage

    /// Which area it's in, and its stage there.
    private func areaMenu(_ page: SubjectPage, _ areas: [SubjectPage.AreaChoice]) -> some View {
        let current = areas.first { $0.slug == page.area }
        return Menu {
            Section("Area") {
                ForEach(areas, id: \.slug) { area in
                    Button { change(.area(area.slug)) } label: {
                        if area.slug == page.area { Label(area.name, systemImage: "checkmark") } else { Text(area.name) }
                    }
                }
                if page.area != nil { Button("No area") { change(.area(nil)) } }
            }
            if let current, !current.stages.isEmpty, page.record == nil {
                Section("Stage") {
                    ForEach(current.stages, id: \.self) { stage in
                        Button { change(.stage(stage)) } label: {
                            if stage == page.stage { Label(stage, systemImage: "checkmark") } else { Text(stage) }
                        }
                    }
                }
            }
        } label: {
            HStack(spacing: 5) {
                let label = [current?.name, page.stage].compactMap { $0 }.joined(separator: " · ")
                Text(label.isEmpty ? "Area" : label).lineLimit(1)
                Image(systemName: "chevron.down").font(.system(size: scaled(10), weight: .semibold))
            }
            .font(.system(size: scaled(13), weight: .medium))
            .foregroundStyle(current == nil ? Theme.secondary : Theme.primary)
            .padding(.horizontal, 12)
            .frame(height: 32)
            .background(Theme.fill, in: Capsule())
        }
        .accessibilityLabel(current.map { "Area: \($0.name)" } ?? "Choose an area")
    }

    // MARK: Type and key apps

    /// The project's type, and which apps hold what matters for it: the type's, or this project's own.
    private var typeMenu: some View {
        let type = page?.type
        let keys = Set(page?.key_apps ?? [])
        let own = page?.own_key == true || type == nil
        return Menu {
            Section("Type") {
                ForEach(page?.types ?? [], id: \.name) { kind in
                    Button { change(.type(kind.name)) } label: {
                        if kind.name == type { Label(kind.name, systemImage: "checkmark") } else { Text(kind.name) }
                    }
                }
                Button("New type…", systemImage: "plus") {
                    newType = ""
                    namingType = true
                }
                if type != nil { Button("No type") { change(.type("")) } }
            }
            Section(own ? "Key apps for this project" : "Key apps for every \(type ?? "")") {
                ForEach(SubjectPage.apps, id: \.kind) { app in
                    Button {
                        var chosen = keys
                        if chosen.contains(app.kind) { chosen.remove(app.kind) } else { chosen.insert(app.kind) }
                        let ordered = SubjectPage.apps.map(\.kind).filter(chosen.contains)
                        change(own ? .key(ordered) : .typeKey(ordered))
                    } label: {
                        if keys.contains(app.kind) { Label(app.name, systemImage: "checkmark") } else { Text(app.name) }
                    }
                }
            }
            if let type {
                if page?.own_key == true {
                    Button("Use \(type)'s key apps", systemImage: "arrow.uturn.backward") { change(.key(nil)) }
                } else {
                    Button("Choose for this project only", systemImage: "slider.horizontal.3") {
                        change(.key(SubjectPage.apps.map(\.kind).filter(keys.contains)))
                    }
                }
            }
        } label: {
            HStack(spacing: 5) {
                Text(type ?? "Type").lineLimit(1)
                Image(systemName: "chevron.down").font(.system(size: scaled(10), weight: .semibold))
            }
            .font(.system(size: scaled(13), weight: .medium))
            .foregroundStyle(type == nil ? Theme.secondary : Theme.primary)
            .padding(.horizontal, 12)
            .frame(height: 32)
            .background(Theme.fill, in: Capsule())
        }
        .accessibilityLabel(type.map { "Type: \($0). Key apps" } ?? "Choose a type and key apps")
    }

    // MARK: Sources

    private var sources: [SubjectPage.Source] { page?.sources ?? [] }

    /// Sources by app, in the order they first appear (key ones lead), each app once.
    private var sourceGroups: [(app: String, sources: [SubjectPage.Source])] {
        var order: [String] = []
        var groups: [String: [SubjectPage.Source]] = [:]
        for source in sources {
            if groups[source.appName] == nil { order.append(source.appName) }
            groups[source.appName, default: []].append(source)
        }
        return order.map { ($0, groups[$0] ?? []) }
    }

    private var sourcesSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                SectionLabel(text: "Sources", tint: accent, symbol: "link", help: Help.sources)
                Spacer()
                Button("Add a link") {
                    newLink = ""
                    addingLink = true
                }
                .font(.system(size: scaled(13)))
                .foregroundStyle(Theme.secondary)
            }
            .padding(.horizontal, 4)
            ForEach(sourceGroups, id: \.app) { group in sourceGroup(group.app, group.sources) }
            if sources.isEmpty {
                Text("Links on its cards gather here by app, and bots add the records it lives in, such as a CRM row or Linear issues.")
                    .font(.system(size: scaled(13))).foregroundStyle(Theme.tertiary).padding(.horizontal, 4)
            }
        }
    }

    /// One app's sources: its name and count, then each one, with the fields of those that hold the truth.
    private func sourceGroup(_ app: String, _ items: [SubjectPage.Source]) -> some View {
        let shown = Array(items.prefix(4))
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                AppTile(app: app, url: items.first?.url, size: 22)
                Text(app).font(.system(size: scaled(15), weight: .semibold))
                Spacer()
                if items.count > 1 {
                    Text("\(items.count)").font(.system(size: scaled(13))).foregroundStyle(Theme.secondary)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 4)
            ForEach(Array(shown.enumerated()), id: \.element.identity) { index, source in
                if index > 0 { Divider().overlay(Theme.hairline).padding(.leading, 16) }
                if source.kind == "event" || source.kind == "reminder" {
                    datedRow(source)
                } else {
                    sourceRow(source)
                }
            }
            if items.count > shown.count {
                Text("\(items.count - shown.count) more").font(.system(size: scaled(13))).foregroundStyle(Theme.secondary)
                    .padding(.horizontal, 16).padding(.bottom, 12)
            }
        }
        .background(Theme.surfaceRaised, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(Theme.hairline))
    }

    private func sourceRow(_ source: SubjectPage.Source) -> some View {
        Button { open(source) } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Text(source.title?.isEmpty == false ? source.title! : (source.link?.host() ?? source.appName))
                        .font(.system(size: scaled(15))).lineLimit(2)
                    Spacer(minLength: 8)
                    if let at = source.at {
                        Text(Date(timeIntervalSince1970: at).formatted(.relative(presentation: .named)))
                            .font(.system(size: scaled(12))).foregroundStyle(Theme.secondary)
                    }
                }
                if source.isNote, let fields = source.fields, !fields.isEmpty {
                    // What was said, in a sentence or two: whole, not squeezed into a column.
                    Text(fields.map(\.value).joined(separator: " "))
                        .font(.system(size: scaled(14))).foregroundStyle(Theme.secondary).lineLimit(4)
                } else if let fields = source.fields, !fields.isEmpty {
                    LazyVGrid(columns: [GridItem(.flexible(), alignment: .leading), GridItem(.flexible(), alignment: .leading)],
                              alignment: .leading, spacing: 10) {
                        ForEach(fields, id: \.label) { field in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(field.label).font(.system(size: scaled(12))).foregroundStyle(Theme.secondary)
                                Text(field.value).font(.system(size: scaled(15), weight: .semibold)).lineLimit(2)
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 11)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu { sourceMenu(source) }
    }

    private func datedRow(_ source: SubjectPage.Source) -> some View {
        let date = (source.start ?? source.due).flatMap(Self.parseDate)
        return Button { open(source) } label: {
            HStack(spacing: 12) {
                if source.kind == "event", let date {
                    VStack(spacing: 0) {
                        Text(date.formatted(.dateTime.weekday(.abbreviated)).uppercased())
                            .font(.system(size: scaled(10), weight: .bold)).foregroundStyle(Theme.danger)
                        Text(date.formatted(.dateTime.day())).font(.system(size: scaled(17), weight: .semibold))
                    }
                    .frame(width: 34)
                } else {
                    Image(systemName: source.kind == "event" ? "calendar" : "circle")
                        .font(.system(size: scaled(18))).foregroundStyle(Theme.secondary).frame(width: 34)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(source.title ?? "").font(.system(size: scaled(15))).lineLimit(2)
                    if source.kind == "event", let date {
                        Text(date.formatted(date: .omitted, time: .shortened)).font(.system(size: scaled(13))).foregroundStyle(Theme.secondary)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.vertical, 11)
            .padding(.horizontal, 16)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func sourceMenu(_ source: SubjectPage.Source) -> some View {
        if let url = source.url {
            if source.primary != true {
                Button("Mark as key", systemImage: "star") { change(.primarySource(url: url)) }
            }
            Button("Remove from \(name)", systemImage: "minus.circle", role: .destructive) { change(.removeSource(url: url)) }
        } else if source.isNote, let title = source.title {
            Button("Remove from \(name)", systemImage: "minus.circle", role: .destructive) {
                change(.removeNote(kind: source.kind, title: title))
            }
        }
    }

    private static func parseDate(_ text: String) -> Date? {
        if let date = try? Date(text, strategy: .iso8601) { return date }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        for format in ["yyyy-MM-dd'T'HH:mm:ss", "yyyy-MM-dd'T'HH:mm", "yyyy-MM-dd"] {
            formatter.dateFormat = format
            if let date = formatter.date(from: text) { return date }
        }
        return nil
    }

    private func open(_ source: SubjectPage.Source) {
        Haptics.tap()
        if let link = source.link { return openURL(link) }
        if source.kind == "event", let date = (source.start ?? source.due).flatMap(Self.parseDate),
           let url = URL(string: "calshow:\(date.timeIntervalSinceReferenceDate)") {
            return openURL(url)
        }
        if source.kind == "reminder", let url = URL(string: "x-apple-reminderkit://") { openURL(url) }
    }

    private func addLink() {
        var text = newLink.trimmingCharacters(in: .whitespacesAndNewlines)
        if !text.isEmpty, !text.contains("://") { text = "https://" + text }
        guard let url = URL(string: text), url.scheme?.hasPrefix("http") == true, url.host() != nil else { return }
        change(.addSource(url: text, title: ""))
    }

    private func change(_ change: ProjectChange) {
        Haptics.step()
        guard let api = store.bridgeAPI else { return }
        Task {
            _ = try? await api.changeProject(page?.subject ?? name, change)
            await load()
        }
    }

    private func summary(_ page: SubjectPage) -> String {
        let bots = Set(page.items.compactMap(\.profile)).count
        let cards = page.items.filter { $0.kind == "card" }.count
        let tasks = page.items.filter { $0.kind == "task" }.count
        var parts = ["\(cards) card\(cards == 1 ? "" : "s")"]
        if tasks > 0 { parts.append("\(tasks) task\(tasks == 1 ? "" : "s")") }
        if bots > 1 { parts.append("from \(bots) bots") }
        if !waiting.isEmpty { parts.append("\(waiting.count) waiting") }
        return parts.joined(separator: " · ")
    }

    /// What was said about it in your chats, as the last look found it. A line opens that bot's chat.
    @ViewBuilder private var talkSection: some View {
        if let talk = page?.talk, !talk.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text("In your chats").font(.system(size: scaled(14), weight: .medium)).foregroundStyle(Theme.secondary)
                    .padding(.horizontal, 4)
                SettingsCard {
                    ForEach(Array(talk.enumerated()), id: \.offset) { index, line in
                        if index > 0 { CardDivider() }
                        talkRow(line)
                    }
                }
            }
        }
    }

    private func talkRow(_ line: SubjectPage.Talk) -> some View {
        let speaker = bot(line.bot)
        let day = line.date.flatMap { $0.isEmpty ? nil : ProjectList.Project.Due(date: $0).day }
        return Button {
            guard let speaker else { return }
            Haptics.tap()
            dismiss()
            store.pendingChat = speaker
        } label: {
            HStack(spacing: 12) {
                if let speaker { BotFace(bot: speaker, size: 32) }
                VStack(alignment: .leading, spacing: 2) {
                    Text(line.text).font(.system(size: scaled(16))).lineLimit(3)
                    Text([speaker?.name, day?.formatted(.dateTime.month(.abbreviated).day())].compactMap(\.self).joined(separator: " · "))
                        .font(.system(size: scaled(13))).foregroundStyle(Theme.secondary)
                }
                Spacer(minLength: 0)
            }
            .padding(.vertical, 12).padding(.horizontal, 18)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func section(_ title: String?, _ items: [SubjectPage.Item]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if let title {
                Text(title).font(.system(size: scaled(14), weight: .medium)).foregroundStyle(Theme.secondary)
                    .padding(.horizontal, 4)
            }
            SettingsCard {
                ForEach(Array(items.enumerated()), id: \.element.identity) { index, item in
                    if index > 0 { CardDivider() }
                    row(item)
                }
            }
        }
    }

    private func row(_ item: SubjectPage.Item) -> some View {
        Button { open(item) } label: {
            HStack(spacing: 12) {
                if item.kind == "tiding" || item.kind == "task" {
                    Image(systemName: item.kind == "task" ? "checklist" : "sparkles")
                        .font(.system(size: scaled(15), weight: .medium))
                        .foregroundStyle(Theme.secondary)
                        .frame(width: 32, height: 32)
                        .background(Theme.fill, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                } else if let bot = bot(item.profile) {
                    BotFace(bot: bot, size: 32)
                } else {
                    AppTile(app: item.app, url: nil, size: 32)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.title.isEmpty ? (item.app ?? "Card") : item.title)
                        .font(.system(size: scaled(16))).lineLimit(2)
                    Text(detail(item)).font(.system(size: scaled(13))).foregroundStyle(Theme.secondary).lineLimit(1)
                }
                Spacer(minLength: 0)
                if item.waiting == true {
                    Circle().fill(Theme.danger).frame(width: 8, height: 8).accessibilityLabel("Waiting on you")
                }
            }
            .padding(.vertical, 12)
            // As inside every other card of rows.
            .padding(.horizontal, 18)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func detail(_ item: SubjectPage.Item) -> String {
        let when = item.date.formatted(.relative(presentation: .named))
        if item.kind == "tiding" { return "Tidings · \(when)" }
        if item.kind == "task" {
            let who = bot(item.profile)?.name ?? item.profile
            return ["Kanban", item.status, who, when].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
        }
        let who = bot(item.profile)?.name ?? item.profile ?? ""
        return [who, item.status, when].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
    }

    private func bot(_ profile: String?) -> Bot? {
        guard let profile else { return nil }
        return store.bots.first { $0.profile == profile }
    }

    private func open(_ item: SubjectPage.Item) {
        Haptics.step()
        if item.kind == "tiding" {
            dismiss()
            store.pendingScreen = "tidings"
            return
        }
        // A Kanban task lives on the board, which Hermes Desktop shows.
        if item.kind == "task" { return }
        guard let bot = bot(item.profile), let message = item.message else { return }
        dismiss()
        store.pendingJump = .init(profile: bot.profile, message: message)
        if let session = item.session, session != bot.sessionId { store.pendingSession = session }
        store.pendingChat = bot
    }

    private func load() async {
        guard let api = store.bridgeAPI else {
            problem = "Connect to your \(Host.name) to see everything about \(name)."
            return
        }
        do {
            page = try await api.subject(name)
        } catch {
            problem = "Couldn't gather everything about \(name). " + AppStore.friendly(error)
        }
    }
}

/// The small label on a card naming its subject. Tapping it opens everything about that subject.
struct SubjectChip: View {
    let name: String
    @State private var showing = false
    @Environment(AppStore.self) private var store

    var body: some View {
        Button {
            Haptics.tap()
            showing = true
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "circle.hexagongrid").font(.system(size: scaled(11), weight: .semibold))
                Text(name).lineLimit(1)
                Image(systemName: "chevron.right").font(.system(size: scaled(10), weight: .semibold))
            }
            .font(.system(size: scaled(13), weight: .medium))
            .foregroundStyle(Theme.secondary)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(Theme.fill, in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Everything about \(name)")
        .sheet(isPresented: $showing) { SubjectView(name: name).environment(store).followsCall(always: true) }
    }
}

extension EnvironmentValues {
    /// The project whose page this is, so a card on it doesn't offer to open the same page again.
    @Entry var shownProject: String? = nil
    /// Room a card leaves on its right. In a chat it sits like a bubble from the bot; in a deck it's the page,
    /// centred, with nothing to step aside for.
    @Entry var cardInset: CGFloat = 36
}

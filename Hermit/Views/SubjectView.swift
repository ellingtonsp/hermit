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
    @State private var editing: Editing?
    @State private var dating = false
    /// The sources, chats and cards the page is made from are showing.
    @State private var showsAll = false
    /// Why something asked for here didn't happen, beside the page rather than instead of it.
    @State private var note: String?
    @State private var showsWatching = false
    /// Put away with its ×, on every project: someone who leaves Mail off on purpose needn't be told on each page.
    @AppStorage("mailOffNoteHidden") private var hidesMailOff = false
    /// An answer took the drafts away, to be written again with it.
    @State private var redrafting = false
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
                        HStack(spacing: 7) {
                            Text(page?.subject ?? name).font(.system(size: scaled(22), weight: .bold))
                            if page?.private == true {
                                Image(systemName: "lock.fill").font(.system(size: scaled(13))).foregroundStyle(Theme.secondary)
                                    .accessibilityLabel("Kept off the Lock Screen")
                            }
                        }
                        if let page, page.brief?.line?.isEmpty != false {
                            Text(summary(page)).font(.system(size: scaled(13))).foregroundStyle(Theme.secondary)
                        }
                    }
                    Spacer(minLength: 0)
                    if let page, page.areas?.isEmpty != false { typeMenu }
                    if let page, page.brief != nil || page.dashboard_choice != nil { pageMenu(page) }
                }
                // Where it stands comes first, in a sentence.
                if let brief = page?.brief {
                    if let line = brief.line, !line.isEmpty {
                        Text(line).font(.system(size: scaled(17), weight: .medium)).fixedSize(horizontal: false, vertical: true)
                            .padding(.top, -10)
                    } else if page?.summarizing == true, !building {
                        checkingLine
                    }
                }
                // Its own line, so a project's name has room beside its buttons.
                if let page, page.areas?.isEmpty == false || page.update != nil {
                    HStack(alignment: .top, spacing: 8) {
                        if let areas = page.areas, !areas.isEmpty { areaMenu(page, areas) }
                        if let update = page.update, !building {
                            UpdateLine(update: update, checked: page.checked) { Task { await self.update() } }
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.top, -8)
                }
                if !building { mailLine }
                if let note {
                    Label(note, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                        .font(.system(size: scaled(14))).fixedSize(horizontal: false, vertical: true)
                }
                if page == nil, problem == nil {
                    ProgressView().frame(maxWidth: .infinity).padding(.top, 60)
                } else if let problem {
                    Text(problem).foregroundStyle(Theme.secondary).padding(.top, 40)
                } else if !building, items.isEmpty, sources.isEmpty, page?.talk?.isEmpty != false, page?.record?.url == nil, page?.brief?.line?.isEmpty != false {
                    Text("Nothing else is about \(name) yet.").foregroundStyle(Theme.secondary)
                        .frame(maxWidth: .infinity).padding(.top, 60)
                }
                if let outcome = page?.outcome, !outcome.isEmpty, page?.brief == nil {
                    Text(outcome).font(.system(size: scaled(16))).padding(.horizontal, 4)
                }
                // A checklist shows the date itself, and the page's menu adds one.
                if let page, page.own_due == true, dashboard?.kind != "checklist", page.due != nil || page.brief == nil { dueButton(page.due) }
                if let update = page?.update, building { BuildCard(update: update, tint: accent) }
                if let page, !building { nextStep(page) }
                if let dashboard, !building {
                    ProjectDashboardCard(board: dashboard, due: page?.due, tint: accent,
                                         date: page?.own_due == true ? { dating = true } : nil,
                                         correct: correct, log: log, chips: evidenceChips)
                }
                if dashboard == nil, !building, let kind = ProjectDashboard.asked(page?.dashboard_choice) {
                    HStack(spacing: 8) {
                        if page?.summarizing == true { ProgressView().controlSize(.small) }
                        Text(page?.summarizing == true ? "Working out \(kind)" : "There isn't enough here yet for \(kind).")
                    }
                    .font(.system(size: scaled(14))).foregroundStyle(Theme.secondary)
                }
                if page?.next?.do != "decide" { decide }
                if let page, !building, !otherDrafts(page).isEmpty || page.sent?.isEmpty == false {
                    ReadyCard(drafts: otherDrafts(page), sent: page.sent ?? [], tint: accent, answer: answerDraft) { evidenceChips($0) }
                }
                if redrafting, page?.summarizing == true, page?.drafts?.isEmpty != false {
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text("Writing your drafts again with that")
                    }
                    .font(.system(size: scaled(14))).foregroundStyle(Theme.secondary)
                }
                if let record = page?.record {
                    RecordCard(record: record, tint: accent, stages: stages,
                               elsewhere: Set((page?.brief?.behind ?? []).map(\.field))) { editing = Editing(field: $0) }
                }
                if let page, let brief = page.brief {
                    if let record = page.record, let behind = brief.behind, !behind.isEmpty { behindView(behind, record) }
                    // What waits on you, as the real cards to act on, swiped through.
                    if page.next?.do != "card" { deck }
                    if let actions = brief.actions, !actions.isEmpty {
                        StillOpenCard(actions: actions, tint: accent, correct: correct, chips: evidenceChips)
                    }
                    // With no dashboard, the facts are what there is to see at a glance.
                    if dashboard == nil { factsView(brief) }
                    behindThis(page, brief)
                } else {
                    if let page, !building, page.summary != nil || page.summarizing == true || page.suggested_type != nil {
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
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .bottom, spacing: 0) { if page != nil { askBar } }
        .foregroundStyle(Theme.primary)
        .background(alignment: .top) { AreaBackdrop(tint: accent) }
        .environment(\.shownProject, page?.subject ?? name)
        .background(Theme.surface)
        .presentationCornerRadius(40)
        .task { await load() }
        .refreshable { if page?.update != nil { await update() } else { await load() } }
        .task(id: busy) {
            while !Task.isCancelled, busy {
                try? await Task.sleep(for: .seconds(3))
                if Task.isCancelled { return }
                await load()
            }
        }
        .sheet(isPresented: $showsWatching, onDismiss: { Task { await load() } }) {
            NavigationStack { WatchingView() }.environment(store)
        }
        .sheet(isPresented: $dating) {
            DueEditor(due: page?.due) { change(.due($0)) }
        }
        .sheet(item: $editing) { editing in
            if let record = page?.record { editor(editing, record) }
        }
        // A summary being written arrives a few seconds later.
        .task(id: page?.summarizing == true) {
            guard page?.summarizing == true else { return }
            // The brief comes first, then what it gets ready.
            for _ in 0..<24 where !Task.isCancelled && page?.summarizing == true {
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

    /// Why the page may not know about an email: Mail is off in Watching, with the way there, or couldn't be read.
    @ViewBuilder private var mailLine: some View {
        if page?.mail == "off", !hidesMailOff {
            HStack(spacing: 2) {
                Button { showsWatching = true } label: {
                    (Text("Written without your email. ") + Text("Turn on Mail").foregroundStyle(accent).fontWeight(.semibold))
                        .multilineTextAlignment(.leading).frame(minHeight: 44).contentShape(Rectangle())
                }
                .accessibilityHint("Opens Watching")
                Spacer(minLength: 0)
                Button { withAnimation(.snappy) { hidesMailOff = true } } label: {
                    Image(systemName: "xmark").font(.system(size: scaled(11), weight: .semibold)).frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .accessibilityLabel("Don't show this")
            }
            .buttonStyle(.plain)
            .font(.system(size: scaled(13))).foregroundStyle(Theme.secondary).padding(.vertical, -12)
        } else if page?.mail == "unread" {
            Text("Your email couldn't be read, so this may be out of date.")
                .font(.system(size: scaled(13))).foregroundStyle(Theme.secondary)
        }
    }

    // MARK: Next step

    /// What the page leads with. A choice or a card that has to be answered first is shown itself, in the step's place.
    @ViewBuilder private func nextStep(_ page: SubjectPage) -> some View {
        // Waiting for a day says so itself, with its own way back.
        if let did = page.did, page.next?.do != "parked" { StepDoneRow(did: did) { Task { note = await takeStep("", "undo") } } }
        if page.state == "archived", page.did?.undo != true {
            HStack(spacing: 8) {
                Label("Archived", systemImage: "archivebox").foregroundStyle(Theme.secondary)
                Spacer(minLength: 0)
                Button("Bring back") { change(.state("active")) }.buttonStyle(.plain).fontWeight(.semibold)
            }
            .font(.system(size: scaled(14))).padding(.horizontal, 6)
        }
        switch page.next?.do {
        case nil: EmptyView()
        case "decide": decide
        case "card": deck
        default:
            if let step = page.next {
                NextStepCard(step: step, tint: accent) { await takeStep($0.id, $1) } ask: { nudging = true } ready: {
                    ReadyCard(drafts: (page.drafts ?? []).filter { $0.id == step.draft }, sent: [], tint: accent, answer: answerDraft,
                              titled: false) { evidenceChips($0) }
                } chips: { evidenceChips($0) }
            }
        }
    }

    /// Returns why it couldn't, for the card to say.
    private func takeStep(_ id: String, _ how: String) async -> String? {
        guard let api = store.bridgeAPI else { return "Connect to your \(Host.name) first." }
        do {
            page = try await api.takeStep(page?.subject ?? name, id: id, how)
            return nil
        } catch {
            let why = AppStore.friendly(error)
            await load()
            return why
        }
    }

    @ViewBuilder private var decide: some View {
        if let decisions = page?.brief?.toDecide, !decisions.isEmpty, !building {
            DecideCard(decisions: decisions, tint: accent) { question, text in answer(question, text) }
                skip: { correct($0, "skip") } chips: { evidenceChips($0) }
        }
    }

    private var deck: some View {
        DecisionDeck(title: "Waiting on you", tint: accent, cards: waiting.compactMap { item in
            guard let profile = item.profile, let message = item.message else { return nil }
            return DeckCard(profile: profile, session: item.session, message: message, title: item.title, card: item.card)
        }) { card in openDeck(card) }
    }

    /// The drafts not already in the next step.
    private func otherDrafts(_ page: SubjectPage) -> [SubjectPage.Draft] {
        (page.drafts ?? []).filter { page.next?.do != "draft" || $0.id != page.next?.draft }
    }

    // MARK: Record

    /// A field being changed, and the value to begin from when it isn't the row's own.
    private struct Editing: Identifiable {
        let field: SubjectPage.Source.Field
        var start: String?
        var id: String { field.label }
    }

    private func editor(_ editing: Editing, _ record: SubjectPage.Record) -> some View {
        let isStage = editing.field.label == record.stageLabel
        return RecordFieldEditor(field: editing.field, start: editing.start, source: record.source, link: record.link,
                                 choices: isStage ? stages : []) { value in
            changeRecord([(editing.field.label, value)])
        }
    }

    private func behindView(_ behind: [SubjectPage.Brief.Behind], _ record: SubjectPage.Record) -> some View {
        BehindCard(behind: behind, record: record, tint: accent, prepares: areaPrepares) { items in
            changeRecord(items.map { ($0.field, $0.now) })
        } edit: { item in
            guard let field = record.fields?.first(where: { $0.label == item.field }) else { return }
            editing = Editing(field: field, start: item.now)
        } drop: { item in
            correct("\(item.field): \(item.now)", "behind")
        } evidence: { item in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) { ForEach(item.evidence, id: \.self) { evidenceChip($0) } }
            }
        }
    }

    private func changeRecord(_ changes: [(field: String, to: String)]) {
        guard let api = store.bridgeAPI else { return }
        note = nil
        Task {
            do {
                page = try await api.changeRecord(page?.subject ?? name, changes)
            } catch {
                note = AppStore.friendly(error)
            }
        }
    }

    // MARK: Update

    private func update() async {
        guard let api = store.bridgeAPI else { return }
        note = nil
        do {
            page = try await api.updateProject(page?.subject ?? name)
        } catch {
            note = AppStore.friendly(error)
        }
    }

    /// Something on its way on the Mac, so the page looks again until it lands.
    private var busy: Bool {
        page?.update?.running == true || page?.record?.changes?.contains { $0.state == "working" } == true
    }

    /// Its page is being filled for the first time.
    private var building: Bool { page?.update?.running == true && page?.update?.build == true }

    private func dueButton(_ due: ProjectList.Project.Due?) -> some View {
        Button { Haptics.tap(); dating = true } label: {
            Label(due.map { ($0.days() ?? 1) < 0 ? $0.label() : "Due \($0.label())" } ?? "Add a date", systemImage: "calendar")
                .font(.system(size: scaled(14), weight: .medium))
                .foregroundStyle((due?.days() ?? 0) < 0 ? Theme.danger : due == nil ? Theme.secondary : Theme.primary)
                .padding(.horizontal, 4).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.top, -8)
    }

    private func answer(_ question: String, _ text: String) {
        Haptics.step()
        guard let api = store.bridgeAPI else { return }
        note = nil
        if page?.drafts?.isEmpty == false { redrafting = true }
        Task {
            do {
                page = try await api.answerQuestion(page?.subject ?? name, question: question, text: text)
            } catch {
                note = AppStore.friendly(error)
            }
        }
    }

    /// Sends a draft or puts it away. Returns why it couldn't, for the draft to say.
    private func answerDraft(_ draft: SubjectPage.Draft, send: Bool, body: String?) async -> String? {
        guard let api = store.bridgeAPI else { return "Connect to your \(Host.name) first." }
        do {
            page = try await api.answerDraft(page?.subject ?? name, draft, send: send, body: body)
            return nil
        } catch {
            // The Mac sends each draft once, so asking again is safe, but it may already have gone.
            let unsure = send && (error as? URLError) != nil
            await load()
            return unsure ? "No answer from your \(Host.name), so it may have gone out. Trying again won't send it twice." : AppStore.friendly(error)
        }
    }

    private var areaPrepares: Bool {
        page?.areas?.first { $0.slug == page?.area }?.prepares == true
    }

    // MARK: Brief

    private var dashboard: ProjectDashboard? { page?.brief?.dashboard.flatMap { $0.isDrawable ? $0 : nil } }
    private var stages: [String] { page?.areas?.first { $0.slug == page?.area }?.stages ?? [] }

    private var checkingLine: some View {
        HStack(spacing: 8) {
            ProgressView().controlSize(.small)
            Text("Checking mail and cards").foregroundStyle(Theme.secondary)
        }
        .font(.system(size: scaled(14)))
    }

    /// What's true now, each fact with what it rests on.
    @ViewBuilder private func factsView(_ brief: SubjectPage.Brief) -> some View {
        if let facts = brief.information, !facts.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                SectionLabel(text: "Where it stands", tint: accent, symbol: "scope", help: Help.standing)
                ProjectPanel(spacing: 12) {
                    ForEach(facts, id: \.self) { briefItem($0, symbol: "circle.fill", small: true) }
                    if let at = brief.at {
                        Text("Checked against mail \(Date(timeIntervalSince1970: at).formatted(.relative(presentation: .named)))")
                            .font(.system(size: scaled(12))).foregroundStyle(Theme.tertiary)
                    }
                }
            }
        }
    }

    /// Everything the page is made from, folded into one row until it's wanted.
    @ViewBuilder private func behindThis(_ page: SubjectPage, _ brief: SubjectPage.Brief) -> some View {
        Button { Haptics.tap(); withAnimation(.snappy) { showsAll.toggle() } } label: {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Everything behind this").font(.system(size: scaled(15), weight: .semibold))
                    Text(behindWords(page)).font(.system(size: scaled(13))).foregroundStyle(Theme.secondary)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.down").font(.system(size: scaled(13), weight: .semibold)).foregroundStyle(Theme.secondary)
                    .rotationEffect(.degrees(showsAll ? 180 : 0))
            }
            .padding(.horizontal, 18).padding(.vertical, 14)
            .background(Theme.background, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(Theme.hairline))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityValue(showsAll ? "Showing" : "Folded away")
        if showsAll {
            if let outcome = page.outcome, !outcome.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    SectionLabel(text: "Done looks like", tint: accent, symbol: "flag.checkered")
                    Text(outcome).font(.system(size: scaled(15))).fixedSize(horizontal: false, vertical: true).padding(.horizontal, 6)
                }
            }
            if dashboard != nil { factsView(brief) }
            sourcesSection
            talkSection
            if !rest.isEmpty { section("Cards", rest) }
        }
    }

    /// "5 sources, 3 chats, 12 cards".
    private func behindWords(_ page: SubjectPage) -> String {
        func count(_ number: Int, _ word: String) -> String? { number == 0 ? nil : "\(number) \(word)\(number == 1 ? "" : "s")" }
        let facts = dashboard == nil ? 0 : page.brief?.information?.count ?? 0
        let parts = [count(facts, "fact"), count(sources.count, "source"), count(page.talk?.count ?? 0, "mention").map { $0 + " in chats" }, count(rest.count, "card")]
        let words = parts.compactMap(\.self).joined(separator: ", ")
        return words.isEmpty ? "Nothing yet. Add a link here" : words
    }

    private var askBar: some View {
        Button { Haptics.tap(); nudging = true } label: {
            HStack(spacing: 10) {
                Image(systemName: "bubble.left.and.text.bubble.right").font(.system(size: scaled(16), weight: .medium))
                Text("Ask about \(page?.subject ?? name)").lineLimit(1)
                Spacer(minLength: 0)
            }
            .font(.system(size: scaled(15))).foregroundStyle(Theme.secondary)
            .padding(.horizontal, 18).frame(height: scaledHeight(50))
            .contentShape(Capsule())
            .glass(Capsule())
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 16).padding(.vertical, 8)
        .frame(maxWidth: 640)
    }

    /// What the page shows, and what can be added to it.
    private func pageMenu(_ page: SubjectPage) -> some View {
        Menu {
            if let choice = page.dashboard_choice {
                Picker("Dashboard", systemImage: "rectangle.3.group", selection: Binding(get: { choice }, set: { choose($0) })) {
                    ForEach(ProjectDashboard.choices, id: \.id) { kind in Label(kind.name, systemImage: kind.symbol).tag(kind.id) }
                }
                .pickerStyle(.menu)
            }
            if page.own_due == true {
                Button(page.due == nil ? "Add a date" : "Change the date", systemImage: "calendar") { dating = true }
            }
            Button("Add a link", systemImage: "link") { newLink = ""; addingLink = true }
            Divider()
            if page.state == "archived" || page.state == "quiet" {
                Button("Make active", systemImage: "arrow.uturn.backward") { change(.state("active")) }
            } else {
                Button("Put on hold", systemImage: "moon.zzz") { change(.state("quiet")) }
            }
            if page.state != "archived" {
                Button("Archive", systemImage: "archivebox") { change(.state("archived")) }
            }
            if let isPrivate = page.private {
                Divider()
                Toggle("Keep off the Lock Screen", systemImage: "lock", isOn: Binding(get: { isPrivate }, set: { change(.keepPrivate($0)) }))
            }
        } label: {
            Image(systemName: "ellipsis").font(.system(size: scaled(18), weight: .medium)).foregroundStyle(Theme.primary)
                .frame(width: 46, height: 46).contentShape(Circle()).glass(Circle())
        }
        .accessibilityLabel("Page options")
    }

    private func choose(_ kind: String) {
        change(.dashboard(kind))
    }

    private func log(_ value: Double?) {
        Haptics.step()
        guard let api = store.bridgeAPI else { return }
        note = nil
        Task {
            do {
                page = try await api.logNumber(page?.subject ?? name, value)
            } catch {
                note = AppStore.friendly(error)
            }
        }
    }

    private func evidenceChips(_ evidence: [SubjectPage.Brief.Evidence]) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) { ForEach(evidence, id: \.self) { evidenceChip($0) } }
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
            // The same choices as holding it, where they can be seen.
            Menu { corrections(item, isAction: label != nil) } label: {
                Image(systemName: "ellipsis").font(.system(size: scaled(13), weight: .semibold)).foregroundStyle(Theme.tertiary)
                    .frame(width: 28, height: 24).contentShape(Rectangle())
            }
            .accessibilityLabel("Correct this")
        }
        .contextMenu {
            corrections(item, isAction: label != nil)
        }
    }

    @ViewBuilder private func corrections(_ item: SubjectPage.Brief.Item, isAction: Bool) -> some View {
        if isAction, page?.update != nil { Button("Done", systemImage: "checkmark.circle") { correct(item.text, "done") } }
        Button("This is wrong", systemImage: "exclamationmark.bubble") { correct(item.text, "wrong") }
    }

    private func evidenceChip(_ evidence: SubjectPage.Brief.Evidence) -> some View {
        Button {
            Haptics.tap()
            if evidence.kind == "mail", let url = evidence.url.flatMap(URL.init(string:)) {
                // Through the app's own links, so it reaches Gmail; a plain open was filtered out.
                TidingsOpen.open(url)
            } else if evidence.kind == "talk", let bot = store.bots.first(where: { $0.profile == evidence.profile }) {
                dismiss()
                store.pendingChat = bot
            } else if ["record", "note"].contains(evidence.kind), let url = evidence.url.flatMap(URL.init(string:)) {
                openURL(url)
            } else if let profile = evidence.profile, let message = evidence.message,
                      let bot = store.bots.first(where: { $0.profile == profile }) {
                dismiss()
                store.openChat(bot, session: evidence.session, message: message)
            }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: evidence.kind == "mail" ? (evidence.sent == true ? "paperplane" : "envelope")
                      : evidence.kind == "record" ? "tablecells" : evidence.kind == "you" ? "person"
                      : evidence.kind == "note" ? "doc.text" : "bubble.left")
                    .font(.system(size: scaled(10), weight: .semibold))
                Text(evidence.title).lineLimit(1)
                Text(Date(timeIntervalSince1970: evidence.at).formatted(.dateTime.month(.abbreviated).day()))
                    .foregroundStyle(Theme.tertiary)
                // Mail leaves the app for Gmail; a card opens its chat.
                if evidence.leads {
                    Image(systemName: ["card", "talk"].contains(evidence.kind) ? "chevron.right" : "arrow.up.right")
                        .font(.system(size: scaled(9), weight: .bold)).foregroundStyle(Theme.tertiary)
                }
            }
            .font(.system(size: scaled(12), weight: .medium))
            .foregroundStyle(Theme.secondary)
            .padding(.horizontal, 9).frame(height: 24)
            .background(Theme.fill, in: Capsule())
            .frame(maxWidth: 240, alignment: .leading)
        }
        .buttonStyle(.plain)
        .disabled(!evidence.leads)
        .accessibilityLabel("\(evidence.spoken): \(evidence.title)")
    }

    private func openDeck(_ card: DeckCard) {
        guard let bot = store.bots.first(where: { $0.profile == card.profile }) else { return }
        Haptics.step()
        dismiss()
        store.openChat(bot, session: card.session, message: card.message)
    }

    private func correct(_ text: String, _ how: String) {
        Haptics.step()
        guard let api = store.bridgeAPI else { return }
        Task {
            do {
                try await api.wrongBriefItem(project: page?.subject ?? name, text: text, how: how)
            } catch {
                note = AppStore.friendly(error)
            }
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
            do {
                _ = try await api.changeProject(page?.subject ?? name, change)
                note = nil
            } catch {
                note = AppStore.friendly(error)
            }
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
        store.openChat(bot, session: item.session, message: message)
    }

    private func load() async {
        guard let api = store.bridgeAPI else {
            problem = "Connect to your \(Host.name) to see everything about \(name)."
            return
        }
        do {
            page = try await api.subject(name)
            problem = nil
        } catch {
            // A look cut short by the next one isn't a failure, and a page already here stays as it was.
            guard page == nil, !Task.isCancelled else { return }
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

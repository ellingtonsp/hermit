import SwiftUI

/// How an area looks: its symbol and colour, chosen when it's set up.
enum AreaLook {
    static let colors: [(String, Color)] = [
        ("blue", .blue), ("green", .green), ("orange", .orange), ("purple", .purple), ("teal", .teal),
        ("pink", .pink), ("yellow", .yellow), ("gray", .gray),
    ]
    static let symbols = ["briefcase", "chart.line.uptrend.xyaxis", "server.rack", "banknote", "app.badge",
                          "person.2", "house", "airplane", "heart", "book", "hammer", "leaf"]

    static func color(_ area: Area) -> Color {
        colors.first { $0.0 == area.color }?.1
            ?? colors[abs(area.slug.hashValue) % colors.count].1
    }

    static func symbol(_ area: Area) -> String {
        if let symbol = area.symbol, !symbol.isEmpty { return symbol }
        return "square.stack.3d.up"
    }
}

/// An area's tile: its symbol on its colour.
struct AreaTile: View {
    let area: Area
    var size: CGFloat = 34

    var body: some View {
        let tint = AreaLook.color(area)
        Image(systemName: AreaLook.symbol(area))
            .font(.system(size: size * 0.45, weight: .semibold))
            .foregroundStyle(tint)
            .frame(width: size, height: size)
            .background(tint.opacity(0.16), in: RoundedRectangle(cornerRadius: size * 0.28, style: .continuous))
            .accessibilityHidden(true)
    }
}

/// An area on Projects: its name, its pulse in one line, its bots and what needs you.
struct AreaRow: View {
    let area: Area
    @Environment(AppStore.self) private var store

    var body: some View {
        HStack(spacing: 12) {
            AreaTile(area: area).opacity(area.isEmpty ? 0.55 : 1)
            VStack(alignment: .leading, spacing: 3) {
                Text(area.name).font(.system(size: scaled(16), weight: .medium))
                    .foregroundStyle(area.isEmpty ? Theme.secondary : Theme.primary)
                if let line = area.pulse?.line {
                    Text(line).font(.system(size: scaled(14))).foregroundStyle(Theme.secondary).lineLimit(1)
                }
                HStack(spacing: 6) {
                    HStack(spacing: -6) {
                        ForEach((area.bots ?? []).compactMap { p in store.bots.first { $0.profile == p } }.prefix(3)) { bot in
                            BotFace(bot: bot, size: 16).clipShape(Circle())
                        }
                    }
                    Text(detail).font(.system(size: scaled(12))).foregroundStyle(Theme.tertiary).lineLimit(1)
                }
            }
            Spacer(minLength: 0)
            if let waiting = area.waiting, waiting > 0 {
                Text("\(waiting)")
                    .font(.system(size: scaled(13), weight: .bold)).monospacedDigit()
                    .foregroundStyle(.white)
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(AreaLook.color(area), in: Capsule())
                    .accessibilityLabel("\(waiting) waiting on you")
            }
            Image(systemName: "chevron.right").font(.system(size: scaled(12), weight: .semibold))
                .foregroundStyle(Theme.tertiary).accessibilityHidden(true)
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private var detail: String {
        if area.isEmpty { return "Nothing here yet" }
        let count = area.projects ?? 0
        return count == 0 ? "No projects" : "\(count) project\(count == 1 ? "" : "s")"
    }
}

/// Where each answer to a suggestion has got to. The page keeps it, since a row scrolled away forgets.
@MainActor @Observable
final class SuggestionAnswers {
    enum Step: Equatable { case working(String), done(String), failed(String) }
    private(set) var steps: [String: Step] = [:]
    /// Answered here, so a page loaded before the answer can't bring one back.
    private(set) var gone: Set<String> = []
    private var overlapped = false

    func left(_ suggestions: [Suggestion]?) -> [Suggestion] { (suggestions ?? []).filter { !gone.contains($0.id) } }

    private var busy: Bool { steps.values.contains { if case .working = $0 { true } else { false } } }

    /// Sends one answer. `reload` is true when another was on its way at the same time: either page could have
    /// been made without the other's change, so neither is right.
    func send(_ id: String, working: String, done: String?, hold: Duration = .seconds(1),
              _ answer: () async throws -> Void, finished: (_ reload: Bool) async -> Void) async {
        if case .working = steps[id] { return }
        if gone.contains(id) { return }
        if busy { overlapped = true }
        steps[id] = .working(working)
        do {
            try await answer()
        } catch {
            steps[id] = .failed(AppStore.friendly(error))
            return
        }
        if let done {
            steps[id] = .done(done)
            Haptics.success()
            try? await Task.sleep(for: hold)
        }
        withAnimation(.snappy) {
            _ = gone.insert(id)
            steps[id] = nil
        }
        let reload = overlapped && !busy
        if reload { overlapped = false }
        await finished(reload)
    }
}

extension Suggestion {
    /// What its card says while an answer is on its way, and once it's in. Turning one down says no more.
    func words(accept: Bool, rename: String?, area: String?, into: String?) -> (working: String, done: String?) {
        guard accept else { return ("Removing…", nil) }
        if changes == true { return ("Changing \(name)…", "Changed") }
        if let target = into ?? (kind == "merge" ? self.into : nil) { return ("Merging into \(target)…", "Merged into \(target)") }
        switch kind {
        case "archive": return ("Archiving…", "Archived")
        case "move": return (area.map { "Moving to \($0)…" } ?? "Moving…", area.map { "Moved to \($0)" } ?? "Moved")
        default:
            let what = rename ?? name
            return ("Adding \(what)…", area.map { "Added to \($0)" } ?? "Added")
        }
    }
}

/// A suggestion: what a bot proposes, why, and what it found, with a yes and a no.
struct SuggestionCard: View {
    let suggestion: Suggestion
    var step: SuggestionAnswers.Step?
    let areas: [Area]
    let projects: [ProjectList.Project]
    let answer: (_ accept: Bool, _ rename: String?, _ area: String?, _ into: String?) -> Void
    @Environment(AppStore.self) private var store
    @State private var renaming = false
    @State private var newName = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                HStack(spacing: -6) {
                    ForEach(faces) { bot in BotFace(bot: bot, size: 20).clipShape(Circle()) }
                }
                Text(heading).font(.system(size: scaled(15), weight: .semibold)).lineLimit(2)
            }
            if let why = suggestion.why, !why.isEmpty {
                Text(why).font(.system(size: scaled(14))).foregroundStyle(Theme.secondary)
            }
            if let found = suggestion.found, !found.isEmpty {
                VStack(alignment: .leading, spacing: 3) {
                    ForEach(found, id: \.self) { line in
                        Label(line, systemImage: "checkmark").font(.system(size: scaled(13))).foregroundStyle(Theme.secondary)
                            .labelStyle(.titleAndIcon).lineLimit(suggestion.bots == nil ? 1 : 2)
                    }
                }
            }
            if let design = suggestion.design, !design.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(design, id: \.self) { line in
                        VStack(alignment: .leading, spacing: 1) {
                            Text(line.label).font(.system(size: scaled(12), weight: .medium)).foregroundStyle(Theme.secondary)
                            if let symbol = line.symbol {
                                Image(systemName: symbol).font(.system(size: scaled(16)))
                            } else {
                                Text(line.value).font(.system(size: scaled(14))).fixedSize(horizontal: false, vertical: true)
                            }
                            if let was = line.was {
                                Text("Now: \(was)").font(.system(size: scaled(13))).foregroundStyle(Theme.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
            }
            if let due = suggestion.due {
                Label("Due \(ProjectList.Project.Due(date: due).label())", systemImage: "calendar")
                    .font(.system(size: scaled(13), weight: .medium)).foregroundStyle(Theme.secondary)
            }
            if case .failed(let problem) = step {
                Label(problem, systemImage: "exclamationmark.triangle.fill")
                    .font(.system(size: scaled(13))).foregroundStyle(.orange)
            }
            switch step {
            case .working(let words):
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text(words).foregroundStyle(Theme.secondary)
                }
                .modifier(StepLine())
            case .done(let words):
                Label(words, systemImage: "checkmark.circle.fill").foregroundStyle(.green).modifier(StepLine())
            default:
                choices
            }
        }
        .animation(.snappy, value: step)
        .padding(14)
        .background(Theme.surfaceRaised, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Theme.hairline))
        .alert("Name it", isPresented: $renaming) {
            TextField("Name", text: $newName)
            Button("Cancel", role: .cancel) {}
            Button("Add") {
                let name = newName.trimmingCharacters(in: .whitespacesAndNewlines)
                if !name.isEmpty { answer(true, name, suggestion.area, nil) }
            }
        }
    }

    /// How it's going, in the buttons' place and as tall as they are, so the card holds still.
    private struct StepLine: ViewModifier {
        func body(content: Content) -> some View {
            content.font(.system(size: scaled(14), weight: .medium)).lineLimit(1)
                .frame(maxWidth: .infinity, minHeight: scaledHeight(32), alignment: .leading)
                .accessibilityElement(children: .combine)
        }
    }

    private var choices: some View {
        HStack(spacing: 8) {
            button(primaryLabel, primary: true) {
                // With no area that fits, it's kept outside them rather than put in the first.
                answer(true, nil, suggestion.kind == "project" ? suggestion.area : nil, nil)
            }
            if suggestion.changes != true, suggestion.kind == "project" || suggestion.kind == "area" {
                button("Rename", primary: false) {
                    newName = suggestion.name
                    renaming = true
                }
            }
            if suggestion.kind == "project", suggestion.changes != true {
                Menu {
                    if !areas.isEmpty {
                        Section("Add to") {
                            ForEach(areas) { area in
                                Button(area.name) { answer(true, nil, area.slug, nil) }
                            }
                        }
                    }
                    Section("Merge into") {
                        ForEach(projects.filter { $0.state != "archived" }.prefix(20), id: \.slug) { project in
                            Button(project.name) { answer(true, nil, nil, project.name) }
                        }
                    }
                } label: {
                    pill("More", primary: false)
                }
            }
            Spacer(minLength: 0)
            Button("Not this") { answer(false, nil, nil, nil) }
                .font(.system(size: scaled(14), weight: .medium))
                .foregroundStyle(Theme.secondary)
        }
    }

    private var faces: [Bot] {
        Array((suggestion.bots ?? [suggestion.by].compactMap(\.self)).compactMap { p in store.bots.first { $0.profile == p } }.prefix(3))
    }

    private var areaName: String? {
        suggestion.area.flatMap { slug in areas.first { $0.slug == slug }?.name }
    }

    private var heading: String {
        switch suggestion.kind {
        case _ where suggestion.changes == true: "Change \(suggestion.name)"
        case "area": "New area: \(suggestion.name)"
        case "merge": "Merge \(suggestion.name) into \(suggestion.into ?? "")"
        case "archive": "Archive \(suggestion.name)"
        case "move": "Move \(suggestion.name) to \(areaName ?? "another area")"
        default: areaName.map { "New in \($0): \(suggestion.name)" } ?? "New project: \(suggestion.name)"
        }
    }

    private var primaryLabel: String {
        switch suggestion.kind {
        case _ where suggestion.changes == true: "Change"
        case "merge": "Merge"
        case "archive": "Archive"
        case "move": "Move"
        default: "Add"
        }
    }

    private func button(_ title: String, primary: Bool, action: @escaping () -> Void) -> some View {
        Button {
            Haptics.tap()
            action()
        } label: { pill(title, primary: primary) }
        .buttonStyle(.plain)
    }

    private func pill(_ title: String, primary: Bool) -> some View {
        Text(title)
            .font(.system(size: scaled(14), weight: .semibold))
            .foregroundStyle(primary ? Theme.pillText : Theme.primary)
            .padding(.horizontal, 14)
            .frame(height: scaledHeight(32))
            .background(primary ? Theme.pill : Theme.fill, in: Capsule())
    }
}

/// One area: its projects by stage, then its pulse, the stream of what isn't a project.
struct AreaView: View {
    let name: String
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.inColumn) private var inColumn
    @State private var page: AreaPage?
    @State private var problem: String?
    @State private var opened: String?
    @State private var editing = false
    @State private var nudging = false
    @State private var answers = SuggestionAnswers()

    /// Starts from the page as last loaded, so it shows at once and then updates.
    init(name: String) {
        self.name = name
        _page = State(initialValue: PageCache.value(PageCache.area(name)))
    }
    @State private var showQuiet = false
    @State private var making: AreaPage.PulseItem?
    @State private var newName = ""

    private var area: Area? { page?.area }
    private var projects: [ProjectList.Project] { (page?.projects ?? []).filter { $0.state != "archived" } }

    var body: some View {
        // One drawer: a project opens inside it, with a way back, instead of another drawer on top.
        NavigationStack {
            content
                .toolbar(.hidden, for: .navigationBar)
                .navigationDestination(item: Binding(get: { opened.map { Named(name: $0) } }, set: { opened = $0?.name })) { item in
                    SubjectView(name: item.name, back: area?.name, tint: area.map(AreaLook.color))
                        .environment(store).toolbar(.hidden, for: .navigationBar)
                        .onDisappear { Task { await load() } }
                }
        }
        .presentationCornerRadius(40)
    }

    private var tint: Color { area.map(AreaLook.color) ?? Theme.secondary }

    private var content: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack(spacing: 14) {
                    if !inColumn { GlassCircleButton(systemName: "xmark", label: "Close") { dismiss() } }
                    if let area { AreaTile(area: area, size: 30) }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(area?.name ?? name).font(.system(size: scaled(19), weight: .semibold))
                        if let about = area?.about, !about.isEmpty {
                            Text(about).font(.system(size: scaled(13))).foregroundStyle(Theme.secondary).lineLimit(2)
                        }
                    }
                    Spacer(minLength: 0)
                    if area != nil {
                        GlassCircleButton(systemName: "bubble.left.and.text.bubble.right", label: "Ask a bot") { nudging = true }
                        GlassCircleButton(systemName: "slider.horizontal.3", label: "Edit area") { editing = true }
                    }
                }
                if page == nil, problem == nil {
                    ProgressView().frame(maxWidth: .infinity).padding(.top, 60)
                }
                if let problem { Text(problem).foregroundStyle(Theme.secondary) }
                if let area, let apps = area.apps, !apps.isEmpty {
                    HStack(spacing: 6) {
                        Text("Lives in").font(.system(size: scaled(13))).foregroundStyle(Theme.tertiary)
                        ForEach(apps, id: \.self) { app in AppTile(app: ProjectsView.appName(app), url: nil, size: 18) }
                    }
                }
                if let area, area.unread == true {
                    Button { editing = true } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange).accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("No bot reads \(area.record ?? "its source of truth")").font(.system(size: scaled(15), weight: .semibold))
                                Text("Stages and dates stay as they are until you choose one.")
                                    .font(.system(size: scaled(13))).foregroundStyle(Theme.secondary)
                            }
                            Spacer(minLength: 0)
                            Text("Choose").font(.system(size: scaled(15), weight: .semibold)).foregroundStyle(tint)
                        }
                        .multilineTextAlignment(.leading)
                        .padding(14)
                        .background(Theme.fill, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.pressable)
                }
                DecisionDeck(title: "Waiting on you", tint: tint, cards: (page?.waiting ?? []).map {
                    DeckCard(profile: $0.profile, session: $0.session, message: $0.message, title: $0.title,
                             project: $0.project, card: $0.card)
                }) { card in
                    guard let bot = store.bots.first(where: { $0.profile == card.profile }) else { return }
                    Haptics.step()
                    dismiss()
                    store.openChat(bot, session: card.session, message: card.message)
                }
                let suggestions = answers.left(page?.suggestions)
                if !suggestions.isEmpty {
                    ForEach(suggestions) { suggestion in
                        SuggestionCard(suggestion: suggestion, step: answers.steps[suggestion.id], areas: area.map { [$0] } ?? [], projects: projects) { accept, rename, area, into in
                            answer(suggestion, accept: accept, rename: rename, area: area, into: into)
                        }
                    }
                }
                if !projects.isEmpty {
                    projectsSection
                } else if page?.area != nil {
                    Text("No projects here yet. On Projects, hold one and choose Area to move it here, or ask a bot to suggest some.")
                        .font(.system(size: scaled(14))).foregroundStyle(Theme.secondary).padding(.horizontal, 6)
                }
                pulseSection
            }
            .padding(16)
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
        }
        .foregroundStyle(Theme.primary)
        .background(alignment: .top) { AreaBackdrop(tint: tint) }
        .background(Theme.surface)
        .task { await load() }
        .refreshable { await load() }
        // A project page opened from here can open a chat; this page closes too, so the chat isn't left behind it.
        .onChange(of: store.pendingChat?.profile) { _, profile in
            if profile != nil { dismiss() }
        }
        .sheet(isPresented: $editing) {
            if let area {
                AreaEditor(area: area) { _ in Task { await load() } }.environment(store)
            }
        }
        .sheet(isPresented: $nudging) {
            if let area {
                NudgeSheet(project: nil, area: area.name, suggested: area.bots ?? []) { bot in
                    dismiss()
                    store.pendingChat = bot
                }
                .environment(store)
            }
        }
        .alert("Make a project", isPresented: Binding(get: { making != nil }, set: { if !$0 { making = nil } })) {
            TextField("Name", text: $newName)
            Button("Cancel", role: .cancel) { making = nil }
            Button("Make") { makeProject() }
        } message: {
            Text("This card becomes its first. Later cards about it join it.")
        }
    }

    private struct Named: Identifiable, Hashable { let name: String; var id: String { name } }

    // MARK: Projects, by stage

    private var stages: [String] {
        let declared = area?.stages ?? []
        let used = projects.compactMap(\.stage).filter { !declared.contains($0) }
        return declared + Array(Set(used)).sorted()
    }

    /// An older bridge says nothing, and lists by stage as before.
    private var sort: String { area?.sort ?? "stage" }

    private func byDate(_ projects: [ProjectList.Project]) -> [(String?, [ProjectList.Project])] {
        let due = DueGroups(projects)
        let dated: [(String?, [ProjectList.Project])] = [("Late", due.late), ("Today", due.today), ("Next 7 days", due.soon), ("Later", due.later)]
            .filter { !$0.1.isEmpty }
        return due.undated.isEmpty ? dated : dated + [(dated.isEmpty ? nil : "No date", due.undated)]
    }

    /// Its stage, where the list isn't already by stage, and when something last came in.
    private func detail(_ project: ProjectList.Project) -> String {
        let when = project.date.formatted(.relative(presentation: .named))
        guard sort != "stage", let stage = project.stage, !stage.isEmpty else { return when }
        return stage + " · " + when
    }

    @ViewBuilder private var projectsSection: some View {
        let live = projects.filter { $0.state != "quiet" }
        let quiet = projects.filter { $0.state == "quiet" }
        VStack(alignment: .leading, spacing: 10) {
            if !stages.isEmpty {
                // How many are at each stage, left to right.
                HStack(spacing: 2) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(stages, id: \.self) { stage in
                            let count = live.filter { $0.stage == stage }.count
                            HStack(spacing: 4) {
                                Text(stage)
                                Text("\(count)").monospacedDigit().opacity(0.6)
                            }
                            .font(.system(size: scaled(13), weight: .semibold))
                            .foregroundStyle(count > 0 ? tint : Theme.tertiary)
                            .padding(.horizontal, 10).frame(height: 28)
                            .background(count > 0 ? tint.opacity(0.14) : Theme.fill, in: Capsule())
                        }
                    }
                }
                HelpButton(topic: Help.stages)
                }
            }
            let groups: [(String?, [ProjectList.Project])] = sort == "next" ? byDate(live)
                : sort == "recent" ? [(nil, live.sorted { $0.at > $1.at })].filter { !$0.1.isEmpty }
                : stages.isEmpty
                ? [(nil, live)]
                : stages.map { stage in (stage, live.filter { $0.stage == stage }) }.filter { !$0.1.isEmpty }
                    + [("No stage", live.filter { $0.stage == nil || !stages.contains($0.stage ?? "") })].filter { !$0.1.isEmpty }
            ForEach(groups, id: \.0) { title, items in
                if let title { SectionLabel(text: title, tint: tint) }
                SettingsCard {
                    ForEach(Array(items.enumerated()), id: \.element.slug) { index, project in
                        if index > 0 { CardDivider() }
                        projectRow(project)
                    }
                }
            }
            if !quiet.isEmpty {
                Button {
                    withAnimation(.snappy) { showQuiet.toggle() }
                } label: {
                    HStack {
                        Text("Quiet \(quiet.count)")
                        Spacer()
                        Image(systemName: showQuiet ? "chevron.up" : "chevron.down")
                    }
                    .font(.system(size: scaled(14), weight: .medium)).foregroundStyle(Theme.secondary)
                    .padding(.horizontal, 6)
                }
                .buttonStyle(.plain)
                if showQuiet {
                    SettingsCard {
                        ForEach(Array(quiet.enumerated()), id: \.element.slug) { index, project in
                            if index > 0 { CardDivider() }
                            projectRow(project)
                        }
                    }
                }
            }
        }
    }

    private func projectRow(_ project: ProjectList.Project) -> some View {
        Button {
            Haptics.tap()
            opened = project.name
        } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(project.name).font(.system(size: scaled(16), weight: .medium))
                    if let next = project.next {
                        Text(ProjectsView.trimmed(next.title, of: project.name)).font(.system(size: scaled(14))).lineLimit(2)
                    } else if let summary = project.summary {
                        Text(summary).font(.system(size: scaled(14))).foregroundStyle(Theme.secondary).lineLimit(2)
                    } else if let latest = project.latest {
                        Text(ProjectsView.trimmed(latest.title, of: project.name)).font(.system(size: scaled(14)))
                            .foregroundStyle(Theme.secondary).lineLimit(2)
                    }
                    // A waiting card already says what's next.
                    if project.next == nil, project.building != true, let step = project.step {
                        Label(step.text, systemImage: "arrow.forward.circle").font(.system(size: scaled(13), weight: .medium))
                            .foregroundStyle(Theme.primary).lineLimit(1)
                    }
                    Text(detail(project))
                        .font(.system(size: scaled(12))).foregroundStyle(Theme.tertiary)
                }
                Spacer(minLength: 0)
                if let due = project.due { DueLabel(due: due) }
                if project.forYou > 0 {
                    Text("\(project.forYou)").font(.system(size: scaled(12), weight: .bold)).monospacedDigit()
                        .foregroundStyle(.white)
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .background(tint, in: Capsule())
                        .accessibilityLabel("\(project.forYou) waiting on you")
                }
                Image(systemName: "chevron.right").font(.system(size: scaled(12), weight: .semibold))
                    .foregroundStyle(Theme.tertiary).accessibilityHidden(true)
            }
            .padding(.vertical, 12)
            .padding(.horizontal, 18)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            // Where the area keeps records, the stage is the row's, changed there.
            if !stages.isEmpty, (area?.record ?? "").isEmpty {
                Section("Stage") {
                    ForEach(stages, id: \.self) { stage in
                        Button { change(project.name, .stage(stage)) } label: {
                            if project.stage == stage { Label(stage, systemImage: "checkmark") } else { Text(stage) }
                        }
                    }
                }
            }
            Button("Quiet", systemImage: "moon") { change(project.name, .state("quiet")) }
            Button("Archive", systemImage: "archivebox") { change(project.name, .state("archived")) }
            Button("Take out of this area", systemImage: "arrow.uturn.backward") { change(project.name, .area(nil)) }
        }
    }

    // MARK: Pulse

    @ViewBuilder private var pulseSection: some View {
        let items = page?.pulse ?? []
        if page != nil {
            VStack(alignment: .leading, spacing: 8) {
                SectionLabel(text: "Pulse", tint: tint, symbol: "waveform.path.ecg", help: Help.pulse)
                if items.isEmpty {
                    Text("Cards here that aren't about a project show up as they come.")
                        .font(.system(size: scaled(14))).foregroundStyle(Theme.secondary).padding(.horizontal, 6)
                } else {
                    SettingsCard {
                        ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                            if index > 0 { CardDivider() }
                            pulseRow(item)
                        }
                    }
                    Text("Hold one to make it a project.").font(.system(size: scaled(12))).foregroundStyle(Theme.tertiary)
                        .padding(.leading, 6)
                }
            }
        }
    }

    private func pulseRow(_ item: AreaPage.PulseItem) -> some View {
        Button { open(item) } label: {
            HStack(spacing: 12) {
                if let bot = store.bots.first(where: { $0.profile == item.profile }) {
                    BotFace(bot: bot, size: 28)
                } else {
                    AppTile(app: item.app, url: nil, size: 28)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.title.isEmpty ? (item.app ?? "Card") : item.title).font(.system(size: scaled(15))).lineLimit(2)
                    Text([item.date.formatted(.relative(presentation: .named)),
                          (item.count ?? 1) > 1 ? "\(item.count ?? 1) times" : nil].compactMap { $0 }.joined(separator: " · "))
                        .font(.system(size: scaled(12))).foregroundStyle(Theme.tertiary)
                }
                Spacer(minLength: 0)
                if item.waiting == true {
                    Circle().fill(tint).frame(width: 8, height: 8).accessibilityLabel("Waiting on you")
                }
                Image(systemName: "bubble.left").font(.system(size: scaled(12), weight: .semibold))
                    .foregroundStyle(Theme.tertiary).accessibilityLabel("Opens the chat")
            }
            .padding(.vertical, 10)
            .padding(.horizontal, 18)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button("Make a project", systemImage: "plus.square.on.square") {
                newName = item.title
                making = item
            }
        }
    }

    private func open(_ item: AreaPage.PulseItem) {
        guard let bot = store.bots.first(where: { $0.profile == item.profile }) else { return }
        Haptics.step()
        dismiss()
        store.openChat(bot, session: item.session, message: item.message)
    }

    // MARK: Changes

    private func makeProject() {
        let name = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let item = making, let area, !name.isEmpty else { return }
        making = nil
        change(name, .fromCard(key: item.key, area: area.slug))
    }

    private func change(_ name: String, _ change: ProjectChange) {
        Haptics.step()
        guard let api = store.bridgeAPI else { return }
        Task {
            do {
                _ = try await api.changeProject(name, change)
                await load()
            } catch {
                problem = "Couldn't change \(name). " + AppStore.friendly(error)
            }
        }
    }

    private func answer(_ suggestion: Suggestion, accept: Bool, rename: String?, area: String?, into: String?) {
        guard let api = store.bridgeAPI else { return }
        let words = suggestion.words(accept: accept, rename: rename, area: area == nil ? nil : self.area?.name, into: into)
        Task {
            await answers.send(suggestion.id, working: words.working, done: words.done) {
                _ = try await api.answer(suggestion, accept: accept, rename: rename, area: area, into: into)
            } finished: { _ in await load() }
        }
    }

    private func load() async {
        guard let api = store.bridgeAPI else {
            problem = "Connect to your \(Host.name) to see this area."
            return
        }
        do {
            let loaded = try await api.area(name)
            withAnimation(.snappy) { page = loaded }
            problem = loaded.area == nil ? "This area isn't there any more." : nil
        } catch {
            problem = "Couldn't load this area. " + AppStore.friendly(error)
        }
    }
}

/// Setting up an area in plain words: what it's about, where it lives, what a project is there, its stages,
/// its bots, and its rules.
struct AreaEditor: View {
    let area: Area?
    /// Saved, with the area's name as it now is.
    let done: (String) -> Void
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var about = ""
    @State private var projectIs = ""
    @State private var stages = ""
    @State private var finished = FinishedStages()
    @State private var raising = ""
    @State private var apps: Set<String> = []
    @State private var bots: Set<String> = []
    @State private var botsAdd = false
    @State private var prepares = false
    @State private var record = ""
    @State private var recordBot = ""
    @State private var quietDays = 10
    /// Empty until chosen, so the Mac's own choice for the area stands.
    @State private var quietBy = ""
    @State private var sort = ""
    @State private var nextUp = true
    @State private var symbol = ""
    @State private var color = ""
    @State private var problem: String?
    @State private var removing = false
    /// The connectors bots have, such as Wispr Flow, from Projects as last loaded and then fresh.
    @State private var connectors: [ProjectList.Connector] =
        (PageCache.value(PageCache.projects) as ProjectList?)?.connectors ?? []

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name, such as Sales or Family", text: $name)
                    TextField("What it's about", text: $about, axis: .vertical).lineLimit(1...3)
                }
                Section {
                    TextField("A deal, a trip, a release…", text: $projectIs)
                    TextField("Stages, separated by commas", text: $stages)
                } header: {
                    HelpHeader(text: "A project here is", help: Help.projectIs)
                } footer: {
                    HStack(spacing: 2) {
                        Text("Stages, such as Lead, Demo, Proposal, Won.")
                        HelpButton(topic: Help.stages).padding(.vertical, -6)
                    }
                }
                if keepsRaising {
                    Section {
                        Toggle("Pick the stages that mean it's over", isOn: $finished.chosen)
                        if finished.chosen {
                            ForEach(offeredStages, id: \.self) { stage in
                                Toggle(stage, isOn: Binding(get: { finished.has(stage) }, set: { finished.set(stage, $0) }))
                                    .padding(.leading, 16)
                            }
                        }
                    } header: {
                        HelpHeader(text: "Finished stages", help: Help.finishedStages)
                    } footer: {
                        Text(finishedNote)
                    }
                    Section {
                        TextField("Such as: Once a trip is over, only raise refunds and receipts.", text: $raising, axis: .vertical)
                            .lineLimit(3...8)
                            .onChange(of: raising) { if raising.count > Self.raisingLimit { raising = String(raising.prefix(Self.raisingLimit)) } }
                        if let change = area?.raising_by, raising == area?.raising {
                            HStack {
                                Text("Changed by \(botName(change.bot)) on \(Date(timeIntervalSince1970: change.at).formatted(.dateTime.month().day()))")
                                    .font(.footnote).foregroundStyle(Theme.secondary)
                                Spacer()
                                Button("Undo") { raising = change.was ?? "" }.font(.footnote).buttonStyle(.borderless)
                                    .accessibilityHint("Puts back your earlier words. Save to keep them.")
                            }
                        }
                    } header: {
                        HelpHeader(text: "What's worth raising", help: Help.raising)
                    } footer: {
                        Text("In your own words, or ask a bot to change them. They guide what's listed as open and prepared for you. Nothing is sent or changed without your OK."
                             + (raising.count > Self.raisingLimit - 100 ? " \(raising.count) of \(Self.raisingLimit) characters." : ""))
                    }
                }
                Section {
                    TextField("Such as Notion CRM", text: $record)
                    if !record.trimmingCharacters(in: .whitespaces).isEmpty {
                        // Any bot, not only the area's: with none chosen below, this used to offer nobody.
                        Picker("Read by", selection: $recordBot) {
                            Text(bots.isEmpty ? "No one yet" : "Its first bot").tag("")
                            ForEach(store.bots) { bot in Text(bot.name).tag(bot.profile) }
                        }
                        if bots.isEmpty, recordBot.isEmpty {
                            Label("Choose a bot, or it's never read.", systemImage: "exclamationmark.triangle.fill")
                                .font(.footnote).foregroundStyle(.orange)
                        }
                        if known { Toggle("Show its dates in Next up", isOn: $nextUp) }
                    }
                } header: {
                    HelpHeader(text: "Source of truth", help: Help.sourceOfTruth)
                } footer: {
                    Text("Each project's stage, dates and next step are read from its row there, never guessed. When mail shows the row is out of date, you get the change to approve.")
                }
                Section {
                    ForEach(SubjectPage.apps, id: \.kind) { app in
                        Toggle(app.name, isOn: binding(app.kind, in: $apps))
                    }
                } header: {
                    HelpHeader(text: "Where it lives", help: Help.whereItLives)
                }
                if !connectors.isEmpty {
                    Section {
                        ForEach(connectors, id: \.kind) { connector in
                            Toggle(isOn: binding(connector.kind, in: $apps)) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(connector.name)
                                    Text(reach(connector)).font(.footnote).foregroundStyle(Theme.secondary)
                                }
                            }
                        }
                    } header: {
                        Text("Connectors")
                    } footer: {
                        Text("Your bots' connectors, such as meeting transcripts. A bot in this area searches the ones you choose for each project now and then, and what it finds joins the project's sources and brief.")
                    }
                }
                Section {
                    ForEach(store.bots) { bot in
                        Toggle(isOn: binding(bot.profile, in: $bots)) {
                            HStack(spacing: 10) {
                                BotFace(bot: bot, size: 24)
                                Text(bot.name)
                            }
                        }
                    }
                } header: {
                    HelpHeader(text: "Bots", help: Help.bots)
                }
                Section {
                    Toggle("Prepare drafts and updates", isOn: $prepares)
                    Toggle("Bots add projects without asking", isOn: $botsAdd)
                    Picker("Quiet after", selection: $quietDays) {
                        Text("Never").tag(0)
                        ForEach([5, 7, 10, 14, 21, 30], id: \.self) { Text("\($0) days").tag($0) }
                    }
                    if known, hasRecord, quietDays > 0 {
                        Picker("Quiet counts from", selection: Binding(get: { quietBy.isEmpty ? "record" : quietBy }, set: { quietBy = $0 })) {
                            Text("Cards and dates").tag("record")
                            Text("Cards only").tag("cards")
                        }
                    }
                    if known {
                        Picker("Sort projects by", selection: Binding(
                            get: { sort.isEmpty || (sort == "next" && !hasRecord) ? (hasRecord ? "next" : "stage") : sort }, set: { sort = $0 })) {
                            if hasRecord { Text("Next date").tag("next") }
                            Text("Stage").tag("stage")
                            Text("Recent activity").tag("recent")
                        }
                    }
                } header: {
                    HelpHeader(text: "Rules", help: Help.rules)
                } footer: {
                    Text("Prepared: what's open on your side becomes a draft, a CRM change or an invite to approve, made by the project's bot in its chat. Nothing is sent until you tap. Without the second, a bot suggests each new project and you choose. A project with nothing new for that long goes to Quiet by itself.")
                }
                Section("Look") {
                    Picker("Colour", selection: $color) {
                        ForEach(AreaLook.colors, id: \.0) { entry in Text(entry.0.capitalized).tag(entry.0) }
                    }
                    Picker("Symbol", selection: $symbol) {
                        ForEach(AreaLook.symbols, id: \.self) { Image(systemName: $0).tag($0) }
                    }
                }
                if let problem { Text(problem).foregroundStyle(Theme.secondary) }
                if area != nil {
                    Section {
                        Button("Remove area", role: .destructive) { removing = true }
                    } footer: {
                        Text("Its projects stay; they just aren't in an area.")
                    }
                }
            }
            .navigationTitle(area == nil ? "New area" : "Edit area")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }.disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .confirmationDialog("Remove \(area?.name ?? "this area")?", isPresented: $removing, titleVisibility: .visible) {
                Button("Remove", role: .destructive) { remove() }
            }
        }
        .onAppear {
            guard let area else { return }
            name = area.name
            about = area.about ?? ""
            projectIs = area.project_is ?? ""
            stages = (area.stages ?? []).joined(separator: ", ")
            finished = FinishedStages(area.finished)
            raising = area.raising ?? ""
            apps = Set(area.apps ?? [])
            bots = Set(area.bots ?? [])
            botsAdd = area.bots_add == true
            prepares = area.prepares == true
            record = area.record ?? ""
            recordBot = area.record_bot ?? ""
            quietDays = area.quiet_days ?? 10
            quietBy = area.quiet_by ?? ""
            sort = area.sort ?? ""
            nextUp = area.next_up != false
            symbol = area.symbol ?? ""
            color = area.color ?? ""
        }
        .task {
            if let fresh = try? await store.bridgeAPI?.projects().connectors { connectors = fresh }
        }
    }

    private var hasRecord: Bool { !record.trimmingCharacters(in: .whitespaces).isEmpty }
    /// Whether the Mac's bridge knows these settings. A new area has nothing to go by, so its page offers them after.
    private var known: Bool { area?.sort != nil }

    /// Whether the Mac's bridge keeps finished stages and what's worth raising.
    private var keepsRaising: Bool { area?.raising != nil }
    private static let raisingLimit = 500

    private var stageList: [String] {
        stages.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }
    private var offeredStages: [String] { finished.offered(stages: stageList, others: area?.other_stages ?? []) }

    private var finishedNote: String {
        if !finished.chosen { return "Not chosen yet, so it's judged from each project's stage and what this area is about." }
        if offeredStages.isEmpty { return "There are no stages to pick from yet. Add some above." }
        if finished.picked.isEmpty { return "None picked, so no stage means a project is over." }
        return "At one of these, a project's next date is hidden and you're offered to archive it. A follow-up with its own date still comes up."
    }

    private func binding(_ value: String, in set: Binding<Set<String>>) -> Binding<Bool> {
        Binding(get: { set.wrappedValue.contains(value) },
                set: { on in if on { set.wrappedValue.insert(value) } else { set.wrappedValue.remove(value) } })
    }

    private func botName(_ profile: String) -> String { store.bots.first { $0.profile == profile }?.name ?? profile }

    /// Which of the area's bots have a connector, or which bots do when none of its bots has it.
    private func reach(_ connector: ProjectList.Connector) -> String {
        let names = { (profiles: [String]) in profiles.map(botName) }
        let mine = connector.bots.filter { bots.contains($0) }
        if bots.isEmpty || !mine.isEmpty {
            let shown = names(bots.isEmpty ? connector.bots : mine)
            return shown.count > 2 ? "\(shown[0]), \(shown[1]) and \(shown.count - 2) more" : shown.joined(separator: " and ")
        }
        return "None of this area's bots has it"
    }

    private func save() {
        guard let api = store.bridgeAPI else { return }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let appList: [String] = (SubjectPage.apps.map(\.kind) + connectors.map(\.kind)).filter { apps.contains($0) }
            + apps.filter { $0.hasPrefix("mcp:") && !connectors.map(\.kind).contains($0) }.sorted()
        let botList: [String] = Array(bots).sorted()
        var fields: [String: any Sendable] = [:]
        fields["name"] = area?.name ?? trimmed
        fields["about"] = about
        fields["project_is"] = projectIs
        fields["stages"] = stageList
        fields["apps"] = appList
        fields["bots"] = botList
        fields["bots_add"] = botsAdd
        fields["prepares"] = prepares
        fields["record"] = record.trimmingCharacters(in: .whitespacesAndNewlines)
        fields["record_bot"] = recordBot
        fields["quiet_days"] = quietDays
        // Only what was changed, so an area left alone follows its source of truth if it gains one.
        if !quietBy.isEmpty, quietBy != area?.quiet_by { fields["quiet_by"] = quietBy }
        if !sort.isEmpty, sort != area?.sort { fields["sort"] = sort }
        if nextUp != (area?.next_up != false) { fields["next_up"] = nextUp }
        if keepsRaising {
            // Only what was changed, so another device's choice isn't written over.
            if finished.saved != area?.finished { fields["finished"] = finished.saved.map { $0 as any Sendable } ?? NSNull() }
            if raising != area?.raising { fields["raising"] = raising }
        }
        fields["symbol"] = symbol
        fields["color"] = color
        if let area, area.name != trimmed { fields["rename"] = trimmed }
        Task {
            do {
                _ = try await api.changeArea(fields)
                done(trimmed)
                dismiss()
            } catch {
                problem = "Couldn't save it. " + AppStore.friendly(error)
            }
        }
    }

    private func remove() {
        guard let api = store.bridgeAPI, let area else { return }
        Task {
            do {
                _ = try await api.changeArea(["name": area.name, "remove": true])
                done(area.name)
                dismiss()
            } catch {
                problem = "Couldn't remove it. " + AppStore.friendly(error)
            }
        }
    }
}

/// A soft wash of an area's colour behind the top of its pages, so you can tell where you are.
struct AreaBackdrop: View {
    let tint: Color

    var body: some View {
        LinearGradient(colors: [tint.opacity(0.22), tint.opacity(0.06), .clear], startPoint: .top, endPoint: .bottom)
            .frame(height: 280)
            .ignoresSafeArea()
            .allowsHitTesting(false)
    }
}

/// A section's name, small, in the area's colour, with an optional glyph.
struct SectionLabel: View {
    let text: String
    var tint: Color = Theme.tertiary
    var symbol: String? = nil
    /// What this part of the page is, opened from an ⓘ beside the label.
    var help: HelpTopic? = nil

    var body: some View {
        HStack(spacing: 6) {
            HStack(spacing: 6) {
                if let symbol { Image(systemName: symbol).font(.system(size: scaled(11), weight: .bold)) }
                Text(text.uppercased()).font(.system(size: scaled(12), weight: .bold)).tracking(0.6)
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            if let help { HelpButton(topic: help, tint: tint.opacity(0.7)).padding(.vertical, -6) }
        }
        .foregroundStyle(tint.opacity(0.9))
        .padding(.leading, 6)
    }
}

/// A form section's header with its ⓘ.
struct HelpHeader: View {
    let text: String
    let help: HelpTopic

    var body: some View {
        HStack(spacing: 2) {
            Text(text)
            HelpButton(topic: help).padding(.vertical, -6)
        }
    }
}

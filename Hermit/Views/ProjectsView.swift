import SwiftUI

/// Your projects, in the order you work on them: Focus first, in your order, then Active, then Quiet and
/// Archived folded away. Swipe or long-press to shape one; tap it for everything about it.
struct ProjectsView: View {
    @Environment(AppStore.self) private var store
    /// Set in a wide window, where a page opens beside the list instead of over it.
    @Environment(\.openPage) private var openPage
    /// The last list, so Projects shows at once when you come back to it, then updates.
    @State private var list: ProjectList? = PageCache.value(PageCache.projects)
    @State private var problem: String?
    @State private var opened: String?
    @State private var showQuiet = false
    @State private var showArchived = false
    @State private var naming: Naming?
    @State private var newName = ""
    @State private var forgetting: ProjectList.Project?
    @State private var openedArea: String?
    @State private var newArea = false
    @State private var showLoose = false
    @State private var showLate = false
    @State private var showSuggestions = false
    @State private var choosingChats = false
    @State private var answers = SuggestionAnswers()
    /// A new project on its way to being made.
    @State private var creating: String?
    @State private var describing = false
    /// A project to open once the sheet it was made in has closed.
    @State private var madeProject: String?

    private var building: Bool { list?.projects.contains { $0.building == true } == true }
    private var areas: [Area] { list?.areas ?? [] }
    /// Every area, with the ones that have nothing in them yet last, so a new one shows the moment it's made.
    private var shownAreas: [Area] { areas.filter { !$0.isEmpty } + areas.filter(\.isEmpty) }
    /// An area just made, opened once its editor has closed.
    @State private var madeArea: String?

    /// A name being typed: a new project, a new name for one, or the project to merge one into.
    private enum Naming: Identifiable {
        case create, rename(ProjectList.Project), merge(ProjectList.Project)
        var id: String {
            switch self {
            case .create: "create"
            case .rename(let p): "rename-\(p.slug)"
            case .merge(let p): "merge-\(p.slug)"
            }
        }
    }

    private func projects(_ state: String) -> [ProjectList.Project] { (list?.projects ?? []).filter { $0.state == state } }

    var body: some View {
        List {
            if list == nil, problem == nil {
                ProgressView().frame(maxWidth: .infinity).padding(.top, 60).listRowBackground(Color.clear)
            }
            if let problem {
                // Over a list kept from last time, a failed refresh is a small note, not the page.
                Text(problem).font(list == nil ? nil : .system(size: scaled(13))).foregroundStyle(Theme.secondary)
                    .listRowBackground(Color.clear)
            }
            if let list, list.projects.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "circle.hexagongrid").font(.system(size: scaled(30))).foregroundStyle(Theme.tertiary)
                    Text("No projects yet").foregroundStyle(Theme.secondary)
                    Text("They appear as bots label their cards, or start one yourself.")
                        .font(.system(size: scaled(14))).foregroundStyle(Theme.tertiary).multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity).padding(.top, 50).listRowBackground(Color.clear)
            }
            if list?.sorting == true {
                HStack(spacing: 10) {
                    ProgressView().controlSize(.small)
                    Text("Sorting older cards into projects").foregroundStyle(Theme.secondary)
                }
                .font(.system(size: scaled(14)))
                .listRowBackground(Color.clear)
            }
            if list?.finder?.running == true {
                HStack(spacing: 10) {
                    ProgressView().controlSize(.small)
                    Text("Looking through your chats for projects").foregroundStyle(Theme.secondary)
                }
                .font(.system(size: scaled(14)))
                .listRowBackground(Color.clear)
            }
            // One being set up would otherwise be out of sight inside its area.
            ForEach((list?.projects ?? []).filter { $0.building == true }, id: \.slug) { project in
                Button {
                    Haptics.tap()
                    if let openPage { openPage(.project(project.name)) } else { opened = project.name }
                } label: {
                    HStack(spacing: 10) {
                        ProgressView().controlSize(.small)
                        Text("Setting up \(project.name)").foregroundStyle(Theme.secondary)
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right").font(.system(size: scaled(12), weight: .semibold)).foregroundStyle(Theme.tertiary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .font(.system(size: scaled(14)))
                .listRowBackground(Color.clear)
            }
            if let finder = list?.finder, finder.on == nil {
                FinderOffer { choosingChats = true } decline: { changeFinder(on: false) }
                    .listRowInsets(EdgeInsets(top: 6, leading: 0, bottom: 6, trailing: 0))
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }
            if areas.isEmpty {
                suggestionsSection
                section("Focus", projects("focus"))
                section("Active", projects("active"))
                folded("Quiet", projects("quiet"), open: $showQuiet)
            } else {
                areasHome
            }
            folded("Archived", projects("archived"), open: $showArchived)
            Button {
                newArea = true
            } label: {
                Label(areas.isEmpty ? "Sort projects into areas" : "New area", systemImage: "square.stack.3d.up")
                    .foregroundStyle(Theme.secondary)
            }
            .listRowBackground(Color.clear)
            Button(action: startProject) {
                if let creating {
                    HStack(spacing: 10) {
                        ProgressView().controlSize(.small)
                        Text("Adding \(creating)…").foregroundStyle(Theme.secondary)
                    }
                } else {
                    Label("New project", systemImage: "plus").foregroundStyle(Theme.secondary)
                }
            }
            .disabled(creating != nil)
            .listRowBackground(Color.clear)
            Button {
                Haptics.tap()
                sort()
            } label: {
                Label("Sort older cards into projects", systemImage: "wand.and.stars").foregroundStyle(Theme.secondary)
            }
            .disabled(list?.sorting == true)
            .listRowBackground(Color.clear)
            if let finder = list?.finder, finder.on != nil {
                Button {
                    Haptics.tap()
                    choosingChats = true
                } label: {
                    Label("Find projects in your chats", systemImage: "text.magnifyingglass").foregroundStyle(Theme.secondary)
                }
                .listRowBackground(Color.clear)
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .refreshable { await load() }
        .task { await load() }
        // From the New menu. The bridge has to say what it can do first.
        .task(id: store.startsProject) {
            guard store.startsProject else { return }
            if list == nil { await load() }
            guard !Task.isCancelled else { return }
            store.startsProject = false
            startProject()
        }
        // While the Mac sorts cards, the list fills in as it goes.
        .task(id: list?.sorting == true) {
            guard list?.sorting == true else { return }
            while !Task.isCancelled, list?.sorting == true {
                try? await Task.sleep(for: .seconds(4))
                await load()
            }
        }
        .sheet(item: Binding(get: { openedArea.map { Opened(name: $0) } }, set: { openedArea = $0?.name })) { item in
            AreaView(name: item.name).environment(store).followsCall(always: true)
                .onDisappear { Task { await load() } }
        }
        .task(id: list?.finder?.running == true) {
            while !Task.isCancelled, list?.finder?.running == true {
                try? await Task.sleep(for: .seconds(5))
                await load()
            }
        }
        .sheet(isPresented: $choosingChats) {
            NavigationStack {
                FinderSettingsView(finder: list?.finder) { list = $0 }
                    .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { choosingChats = false } } }
            }
            .environment(store)
        }
        // One being set up says so until its page is filled.
        .task(id: building) {
            while !Task.isCancelled, building {
                try? await Task.sleep(for: .seconds(8))
                await load()
            }
        }
        .sheet(isPresented: $describing, onDismiss: {
            Task { await load() }
            guard let made = madeProject else { return }
            madeProject = nil
            if let openPage { openPage(.project(made)) } else { opened = made }
        }) {
            NewProjectSheet(areas: areas) { madeProject = $0 }.environment(store)
        }
        .sheet(isPresented: $newArea, onDismiss: {
            if let made = madeArea {
                madeArea = nil
                if let openPage { openPage(.area(made)) } else { openedArea = made }
            }
        }) {
            AreaEditor(area: nil) { made in
                madeArea = made
                Task { await load() }
            }
            .environment(store)
        }
        .sheet(item: Binding(get: { opened.map { Opened(name: $0) } }, set: { opened = $0?.name })) { item in
            SubjectView(name: item.name).environment(store).followsCall(always: true)
                .onDisappear { Task { await load() } }
        }
        .alert(title(naming), isPresented: Binding(get: { naming != nil }, set: { if !$0 { naming = nil } })) {
            TextField("Name", text: $newName)
            Button("Cancel", role: .cancel) { naming = nil }
            Button(naming.map(action) ?? "OK") { commitName() }
        }
        .confirmationDialog("Forget \(forgetting?.name ?? "this project")?", isPresented: Binding(
            get: { forgetting != nil }, set: { if !$0 { forgetting = nil } }), titleVisibility: .visible) {
            Button("Forget", role: .destructive) {
                if let project = forgetting { change(project.name, .forget) }
            }
        } message: {
            Text("Its cards stay in their chats. They just stop being gathered here.")
        }
    }

    private struct Opened: Identifiable { let name: String; var id: String { name } }

    /// What bots suggest, then each area with its pulse, then projects in no area.
    @ViewBuilder private var areasHome: some View {
        nextUp
        suggestionsSection
        if !shownAreas.isEmpty {
            Section {
                ForEach(shownAreas) { area in
                    Button {
                        Haptics.tap()
                        if let openPage { openPage(.area(area.name)) } else { openedArea = area.name }
                    } label: { AreaRow(area: area) }
                    .buttonStyle(.plain)
                }
            } header: {
                HelpHeader(text: "Areas", help: Help.areas)
            }
        }
        let loose = (list?.projects ?? []).filter { $0.area == nil && $0.state != "archived" }
        folded("Not in an area", loose, open: $showLoose)
    }

    /// What waits on your yes, a few at a time so they don't bury your areas.
    @ViewBuilder private var suggestionsSection: some View {
        let suggestions = answers.left(list?.suggestions)
        if !suggestions.isEmpty {
            let shown = showSuggestions || suggestions.count <= 4 ? suggestions : Array(suggestions.prefix(3))
            Section("Suggestions") {
                ForEach(shown) { suggestion in
                    SuggestionCard(suggestion: suggestion, step: answers.steps[suggestion.id], areas: areas, projects: list?.projects ?? []) { accept, rename, area, into in
                        answer(suggestion, accept: accept, rename: rename, area: area, into: into)
                    }
                    .listRowInsets(EdgeInsets(top: 6, leading: 0, bottom: 6, trailing: 0))
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                }
                if shown.count < suggestions.count {
                    Button("\(suggestions.count - shown.count) more suggestions") { withAnimation(.snappy) { showSuggestions = true } }
                        .font(.system(size: scaled(14))).foregroundStyle(Theme.secondary)
                }
            }
        }
    }

    /// What's due, across areas: today, what slipped, then the next seven days.
    @ViewBuilder private var nextUp: some View {
        let due = list.map { DueGroups.nextUp($0) }
        if let due, !(due.late + due.today + due.soon).isEmpty {
            // Late ones pile up when nobody moves their dates, so a few stand for the rest.
            let late = showLate || due.late.count <= 4 ? due.late : Array(due.late.prefix(3))
            Section("Next up") {
                ForEach(due.today + late, id: \.slug) { project in dueRow(project) }
                if late.count < due.late.count {
                    Button("\(due.late.count - late.count) more late") { withAnimation(.snappy) { showLate = true } }
                        .font(.system(size: scaled(14))).foregroundStyle(Theme.secondary)
                }
                ForEach(due.soon, id: \.slug) { project in dueRow(project) }
            }
        }
    }

    private func dueRow(_ project: ProjectList.Project) -> some View {
        Button {
            Haptics.tap()
            if let openPage { openPage(.project(project.name)) } else { opened = project.name }
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(project.name).font(.system(size: scaled(16), weight: .medium))
                    if let text = project.due?.text, !text.isEmpty {
                        Text(text).font(.system(size: scaled(14))).foregroundStyle(Theme.secondary).lineLimit(2)
                    }
                }
                Spacer(minLength: 0)
                if let due = project.due { DueLabel(due: due) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu { menu(project) }
    }

    private func changeFinder(on: Bool) {
        guard let api = store.bridgeAPI else { return }
        Task {
            do {
                let updated = try await api.changeFinder(on: on)
                withAnimation(.snappy) { list = updated }
            } catch {
                problem = AppStore.friendly(error)
            }
        }
    }

    private func answer(_ suggestion: Suggestion, accept: Bool, rename: String?, area: String?, into: String?) {
        Haptics.step()
        guard let api = store.bridgeAPI else { return }
        let place = area.flatMap { slug in areas.first { $0.slug == slug }?.name }
        let words = suggestion.words(accept: accept, rename: rename, area: place, into: into)
        Task {
            var updated: ProjectList?
            await answers.send(suggestion.id, working: words.working, done: words.done) {
                updated = try await api.answer(suggestion, accept: accept, rename: rename, area: area, into: into)
            } finished: { reload in
                if let updated { withAnimation(.snappy) { list = updated } }
                if reload { await load() }
            }
        }
    }

    @ViewBuilder
    private func section(_ title: String, _ items: [ProjectList.Project]) -> some View {
        if !items.isEmpty {
            Section(title) {
                ForEach(items, id: \.slug) { project in row(project) }
            }
        }
    }

    @ViewBuilder
    private func folded(_ title: String, _ items: [ProjectList.Project], open: Binding<Bool>) -> some View {
        if !items.isEmpty {
            Section {
                Button {
                    withAnimation(.snappy) { open.wrappedValue.toggle() }
                } label: {
                    HStack {
                        Text(title)
                        Text("\(items.count)").foregroundStyle(Theme.tertiary)
                        Spacer()
                        Image(systemName: open.wrappedValue ? "chevron.up" : "chevron.down")
                            .font(.system(size: scaled(13), weight: .semibold))
                    }
                    .foregroundStyle(Theme.secondary)
                }
                if open.wrappedValue { ForEach(items, id: \.slug) { project in row(project) } }
            }
        }
    }

    private func row(_ project: ProjectList.Project) -> some View {
        Button {
            Haptics.tap()
            if let openPage { openPage(.project(project.name)) } else { opened = project.name }
        } label: {
            HStack(spacing: 12) {
                faces(project)
                VStack(alignment: .leading, spacing: 3) {
                    Text(project.name).font(.system(size: scaled(16), weight: .medium))
                    // What's happening: what waits on you, else the latest card.
                    if project.building == true {
                        HStack(spacing: 6) {
                            ProgressView().controlSize(.mini)
                            Text("Setting it up").font(.system(size: scaled(14))).foregroundStyle(Theme.secondary)
                        }
                    } else if let next = project.next {
                        Text(Self.trimmed(next.title, of: project.name)).font(.system(size: scaled(14))).foregroundStyle(Theme.primary).lineLimit(2)
                    } else if let latest = project.latest {
                        Text(Self.trimmed(latest.title, of: project.name)).font(.system(size: scaled(14))).foregroundStyle(Theme.secondary).lineLimit(2)
                    }
                    // A waiting card already says what's next.
                    if project.next == nil, project.building != true, let step = project.step {
                        Label(step.text, systemImage: "arrow.forward.circle").font(.system(size: scaled(13), weight: .medium))
                            .foregroundStyle(Theme.primary).lineLimit(1)
                    }
                    HStack(spacing: 6) {
                        ForEach(project.apps ?? [], id: \.self) { app in
                            AppTile(app: Self.appName(app), url: nil, size: 16)
                        }
                        Text(detail(project)).font(.system(size: scaled(12))).foregroundStyle(Theme.tertiary).lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
                if project.forYou > 0 {
                    Text("\(project.forYou)")
                        .font(.system(size: scaled(13), weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 7).padding(.vertical, 2)
                        .background(Theme.danger, in: Capsule())
                        .accessibilityLabel("\(project.forYou) waiting on you")
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .swipeActions(edge: .leading) {
            if project.state == "focus" {
                Button("Unfocus", systemImage: "star.slash") { change(project.name, .state("active")) }.tint(.gray)
            } else {
                Button("Focus", systemImage: "star.fill") { change(project.name, .state("focus")) }.tint(.yellow)
            }
        }
        .swipeActions(edge: .trailing) {
            if project.state == "archived" {
                Button("Restore", systemImage: "tray.and.arrow.up") { change(project.name, .state("active")) }.tint(.blue)
            } else {
                Button("Archive", systemImage: "archivebox") { change(project.name, .state("archived")) }.tint(.indigo)
                Button("Quiet", systemImage: "moon") { change(project.name, .state("quiet")) }.tint(.gray)
            }
        }
        .contextMenu { menu(project) }
    }

    @ViewBuilder
    private func menu(_ project: ProjectList.Project) -> some View {
        ForEach([("focus", "Focus", "star"), ("active", "Active", "circle"), ("quiet", "Quiet", "moon"),
                 ("archived", "Archive", "archivebox")], id: \.0) { state, title, icon in
            if project.state != state {
                Button(title, systemImage: icon) { change(project.name, .state(state)) }
            }
        }
        if project.state == "focus" {
            let focus = projects("focus").map(\.name)
            if let index = focus.firstIndex(of: project.name) {
                if index > 0 {
                    Button("Move up", systemImage: "arrow.up") { reorder(focus, from: index, to: index - 1) }
                }
                if index < focus.count - 1 {
                    Button("Move down", systemImage: "arrow.down") { reorder(focus, from: index, to: index + 1) }
                }
            }
        }
        if !areas.isEmpty {
            Menu("Area", systemImage: "square.stack.3d.up") {
                ForEach(areas) { area in
                    Button { change(project.name, .area(area.slug)) } label: {
                        if project.area == area.slug { Label(area.name, systemImage: "checkmark") } else { Text(area.name) }
                    }
                }
                if project.area != nil { Button("No area") { change(project.name, .area(nil)) } }
            }
        }
        Divider()
        Button("Rename", systemImage: "pencil") {
            newName = project.name
            naming = .rename(project)
        }
        Button("Merge into…", systemImage: "arrow.triangle.merge") {
            newName = ""
            naming = .merge(project)
        }
        Button("Forget", systemImage: "trash", role: .destructive) { forgetting = project }
    }

    /// "Acme deal: what's next?" reads as "What's next?" under the name it repeats.
    static func trimmed(_ title: String, of name: String) -> String {
        guard title.lowercased().hasPrefix(name.lowercased()) else { return title }
        let rest = title.dropFirst(name.count).drop { $0 == ":" || $0 == " " || $0 == "-" || $0 == "—" }
        guard let first = rest.first else { return title }
        return first.uppercased() + rest.dropFirst()
    }

    static func appName(_ kind: String) -> String {
        if kind.hasPrefix("mcp:") { return ProjectList.Connector.title(kind) }
        return SubjectPage.apps.first { $0.kind == kind }?.name ?? kind.capitalized
    }

    private func detail(_ project: ProjectList.Project) -> String {
        var parts: [String] = []
        if project.cards > 0 { parts.append("\(project.cards) card\(project.cards == 1 ? "" : "s")") }
        if project.tasks > 0 { parts.append("\(project.tasks) task\(project.tasks == 1 ? "" : "s")") }
        if project.at > 0 { parts.append(project.date.formatted(.relative(presentation: .named))) }
        return parts.isEmpty ? "Nothing yet" : parts.joined(separator: " · ")
    }

    private func faces(_ project: ProjectList.Project) -> some View {
        let bots = project.bots.compactMap { profile in store.bots.first { $0.profile == profile } }.prefix(3)
        return ZStack(alignment: .leading) {
            if bots.isEmpty {
                Image(systemName: "circle.hexagongrid").foregroundStyle(Theme.secondary)
                    .frame(width: 34, height: 34).background(Theme.fill, in: Circle())
            }
            ForEach(Array(bots.enumerated()), id: \.element.id) { index, bot in
                BotFace(bot: bot, size: 30).offset(x: CGFloat(index) * 12)
            }
        }
        .frame(width: 34 + CGFloat(max(0, bots.count - 1)) * 12, alignment: .leading)
    }

    private func title(_ naming: Naming?) -> String {
        switch naming {
        case .create: "New project"
        case .rename: "Rename project"
        case .merge(let project): "Merge \(project.name) into"
        case nil: ""
        }
    }

    private func action(_ naming: Naming) -> String {
        switch naming {
        case .create: "Create"
        case .rename: "Rename"
        case .merge: "Merge"
        }
    }

    private func commitName() {
        let name = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        defer { naming = nil }
        guard !name.isEmpty, let naming else { return }
        switch naming {
        case .create:
            if store.bridgeAPI != nil { creating = name }
            change(name, .create)
        case .rename(let project): change(project.name, .rename(name))
        case .merge(let project): change(project.name, .merge(into: name))
        }
    }

    /// Asks what the project is. An older bridge can only take a name.
    private func startProject() {
        Haptics.tap()
        if list?.builds == true {
            describing = true
        } else {
            newName = ""
            naming = .create
        }
    }

    private func reorder(_ names: [String], from: Int, to: Int) {
        var names = names
        names.swapAt(from, to)
        change(names[to], .order(names))
    }

    private func change(_ name: String, _ change: ProjectChange) {
        Haptics.step()
        guard let api = store.bridgeAPI else { return }
        Task {
            defer { if creating == name { creating = nil } }
            do {
                let updated = try await api.changeProject(name, change)
                withAnimation(.snappy) { list = updated }
            } catch {
                problem = "Couldn't change \(name). " + AppStore.friendly(error)
            }
        }
    }

    private func sort() {
        guard let api = store.bridgeAPI else { return }
        Task {
            do {
                let updated = try await api.sortProjects()
                withAnimation(.snappy) { list = updated }
            } catch {
                problem = "Couldn't start sorting. " + AppStore.friendly(error)
            }
        }
    }

    private func load() async {
        guard let api = store.bridgeAPI else {
            problem = "Connect to your \(Host.name) to see your projects."
            return
        }
        do {
            let loaded = try await api.projects()
            withAnimation(.snappy) { list = loaded }
            problem = nil
        } catch {
            // A look that ended, or a sheet closing, stops a refresh midway: that isn't a failure.
            guard !Task.isCancelled else { return }
            problem = "Couldn't load your projects. " + AppStore.friendly(error)
        }
    }
}

/// When a project is next due: red once it's late, strong today, quiet after that.
struct DueLabel: View {
    let due: ProjectList.Project.Due

    var body: some View {
        let days = due.days() ?? 1
        Text(due.label())
            .font(.system(size: scaled(13), weight: days <= 0 ? .semibold : .regular))
            .foregroundStyle(days < 0 ? Theme.danger : days == 0 ? Theme.primary : Theme.secondary)
            .fixedSize()
            .accessibilityLabel(days < 0 ? due.label() : "Due \(due.label())")
    }
}

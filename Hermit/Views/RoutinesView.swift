import SwiftUI

struct RoutinesView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.inColumn) private var inColumn
    @State private var groups: [(profile: String, jobs: [Job])] = []
    /// Each bot's routines that archive their sessions when done. Missing for a bot whose Mac can't yet.
    @State private var tidy: [String: Set<String>] = [:]
    @State private var loading = true
    @State private var errorText: String?
    @State private var editing: RoutineDraft?
    @State private var deleting: (job: Job, profile: String)?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 14) {
                    if !inColumn { GlassCircleButton(systemName: "xmark", label: "Close") { dismiss() } }
                    PlaceTitle(title: "Routines")
                    Spacer()
                    if let first = store.pairedProfiles.first {
                        GlassCircleButton(systemName: "plus", label: "New routine") { editing = draft(first, nil) }
                    }
                }
                if loading { ProgressView().frame(maxWidth: .infinity).padding(.top, 40) }
                if let errorText { Text(errorText).font(.system(size: scaled(13))).foregroundStyle(Theme.danger) }
                if !loading && groups.allSatisfy(\.jobs.isEmpty) {
                    VStack(spacing: 10) {
                        Image(systemName: "clock.arrow.circlepath").font(.system(size: scaled(30))).foregroundStyle(Theme.tertiary)
                            .accessibilityHidden(true)
                        Text("No routines yet").foregroundStyle(Theme.secondary)
                        Text("Something a bot does on a schedule, such as a summary of your day each morning.")
                            .font(.system(size: scaled(14))).foregroundStyle(Theme.tertiary).multilineTextAlignment(.center)
                        if let first = store.pairedProfiles.first {
                            Button("New Routine") { editing = draft(first, nil) }.buttonStyle(.prominent).padding(.top, 6)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 40)
                }
                ForEach(groups, id: \.profile) { group in
                    if !group.jobs.isEmpty {
                        Text(store.displayName(handle: group.profile))
                            .font(.system(size: scaled(14)))
                            .foregroundStyle(Theme.tertiary)
                            .padding(.leading, 18)
                            .padding(.bottom, -10)
                        SettingsCard {
                            ForEach(group.jobs) { job in
                                JobRow(job: job, edit: { editing = draft(group.profile, job) },
                                       delete: { deleting = (job, group.profile) }) { action in
                                    await perform(action, job: job, profile: group.profile)
                                }
                                if job.id != group.jobs.last?.id { CardDivider() }
                            }
                        }
                    }
                }
            }
            .padding(16)
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
        }
        .foregroundStyle(Theme.primary)
        .background(inColumn ? Theme.background : Theme.surface)
        .toolbar(.hidden, for: .navigationBar)
        .presentationCornerRadius(40)
        .task { await load() }
        .sheet(item: $editing) { draft in
            RoutineEditor(draft: draft, profiles: store.pairedProfiles, canArchive: { tidy[$0] != nil }) { await load() }
                .environment(store)
        }
        .confirmationDialog("Delete \(deleting?.job.name ?? "this routine")?",
                            isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                guard let target = deleting else { return }
                Task {
                    do {
                        try await store.api(for: target.profile)?.deleteJob(target.job.id)
                        await load()
                    } catch {
                        errorText = AppStore.friendly(error)
                    }
                }
            }
        } message: {
            Text("It stops running for good. This can't be undone.")
        }
    }

    private func draft(_ profile: String, _ job: Job?) -> RoutineDraft {
        var draft = RoutineDraft(profile: profile, job: job)
        draft.archives = job?.name.map { tidy[profile]?.contains($0) == true } ?? false
        draft.archived = draft.archives
        return draft
    }

    private func load() async {
        defer { loading = false }
        var result: [(profile: String, jobs: [Job])] = []
        var found: [String: Set<String>] = [:]
        for profile in store.pairedProfiles {
            guard let api = store.api(for: profile) else { continue }
            do {
                result.append((profile, try await api.jobs()))
            } catch {
                errorText = AppStore.friendly(error)
            }
            found[profile] = try? await api.tidyRoutines()
        }
        groups = result
        tidy = found
    }

    private func perform(_ action: String, job: Job, profile: String) async {
        do {
            try await store.api(for: profile)?.job(job.id, action: action)
            await load()
        } catch {
            errorText = AppStore.friendly(error)
        }
    }
}

private struct JobRow: View {
    let job: Job
    let edit: () -> Void
    let delete: () -> Void
    let perform: (String) async -> Void
    @State private var running = false

    /// When it runs, then the one thing worth knowing next: paused, failed, or when it runs again.
    private var detail: (text: String, alarming: Bool) {
        if job.isPaused { return ("Paused", false) }
        if job.failed { return ("Last run didn't finish", true) }
        if let next = job.nextRun, next > .now { return ("Next: \(RoutineSchedule.upcoming(next))", false) }
        return ("", false)
    }

    var body: some View {
        HStack(spacing: 10) {
            Button(action: edit) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(job.name ?? "Routine").font(.system(size: scaled(18))).lineLimit(1)
                    Text(job.scheduleWords ?? "No schedule")
                        .font(.system(size: scaled(14))).foregroundStyle(Theme.secondary).lineLimit(1)
                    if !detail.text.isEmpty {
                        Text(detail.text).font(.system(size: scaled(13)))
                            .foregroundStyle(detail.alarming ? Theme.danger : Theme.tertiary).lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Edit this routine")
            if running { ProgressView() }
            Menu {
                Button("Run Now", systemImage: "play") {
                    running = true
                    Haptics.tap()
                    Task {
                        await perform("run")
                        running = false
                    }
                }
                if job.isPaused {
                    Button("Resume", systemImage: "arrow.clockwise") { Task { await perform("resume") } }
                } else {
                    Button("Pause", systemImage: "pause") { Task { await perform("pause") } }
                }
                Button("Edit", systemImage: "pencil", action: edit)
                Button("Delete", systemImage: "trash", role: .destructive, action: delete)
            } label: {
                Image(systemName: "ellipsis")
                    .foregroundStyle(Theme.secondary)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Actions for \(job.name ?? "routine")")
        }
        .padding(.leading, 18)
        .padding(.trailing, 8)
        .padding(.vertical, 10)
        .opacity(job.isPaused ? 0.6 : 1)
    }
}

/// A routine being written or changed.
struct RoutineDraft: Identifiable {
    /// The choices in the editor. Each one has its own few controls.
    enum Rhythm: String, CaseIterable, Identifiable {
        case minutes = "Every few minutes", hours = "Every few hours", daily = "Every day", weekdays = "Weekdays",
             weekly = "Certain days", monthly = "Every month", custom = "Something else"
        var id: String { rawValue }
    }

    let id = UUID()
    var profile: String
    var jobID: String?
    var name = ""
    var prompt = ""
    var rhythm = Rhythm.daily
    var every = 30
    var time = Calendar.current.date(bySettingHour: 8, minute: 0, second: 0, of: .now) ?? .now
    var days: Set<Int> = [1]
    var monthDay = 1
    var custom = ""
    /// Its sessions archive themselves when a run finishes, with any it opened in other bots.
    var archives = false
    /// What the Mac had, so saving changes it only when it moved.
    var archived = false
    /// The routine's name before this edit.
    let originalName: String?
    /// Where its results went before this edit. A new one's go to the bot's chat.
    let delivery: RoutineDelivery
    /// For one kept inside Hermes: send its results to the chat from now on.
    var movesToChat = false

    init(profile: String, job: Job? = nil) {
        self.profile = profile
        jobID = job?.id
        originalName = job?.name
        delivery = RoutineDelivery(job == nil ? RoutineDelivery.chat : job?.deliver)
        name = job?.name ?? ""
        prompt = job?.prompt ?? ""
        if let job { adopt(RoutineSchedule.parse(job.scheduleText)) }
    }

    /// Sets the controls from a stored schedule, so editing starts from what's there.
    mutating func adopt(_ schedule: RoutineSchedule) {
        func at(_ hour: Int, _ minute: Int) -> Date {
            Calendar.current.date(bySettingHour: hour, minute: minute, second: 0, of: .now) ?? .now
        }
        switch schedule {
        case .minutes(let count): rhythm = .minutes; every = count
        case .hours(let count): rhythm = .hours; every = count
        case .daily(let hour, let minute): rhythm = .daily; time = at(hour, minute)
        case .weekdays(let hour, let minute): rhythm = .weekdays; time = at(hour, minute)
        case .weekly(let chosen, let hour, let minute): rhythm = .weekly; days = chosen; time = at(hour, minute)
        case .monthly(let day, let hour, let minute): rhythm = .monthly; monthDay = day; time = at(hour, minute)
        case .custom(let text): rhythm = .custom; custom = text
        }
    }

    var schedule: RoutineSchedule {
        let parts = Calendar.current.dateComponents([.hour, .minute], from: time)
        let (hour, minute) = (parts.hour ?? 8, parts.minute ?? 0)
        switch rhythm {
        case .minutes: return .minutes(min(max(every, 1), 59))
        case .hours: return .hours(min(max(every, 1), 23))
        case .daily: return .daily(hour: hour, minute: minute)
        case .weekdays: return .weekdays(hour: hour, minute: minute)
        case .weekly: return .weekly(days: days, hour: hour, minute: minute)
        case .monthly: return .monthly(day: monthDay, hour: hour, minute: minute)
        case .custom: return .custom(custom)
        }
    }

    /// What to tell Hermes about where results go. Nil leaves an existing routine's as it is.
    var deliver: String? { jobID == nil || (delivery.isKept && movesToChat) ? RoutineDelivery.chat : nil }

    /// Where results go once it's saved.
    var chosenDelivery: RoutineDelivery { deliver.map { RoutineDelivery($0) } ?? delivery }

    /// Makes the routine, or changes the one it came from.
    func send(to api: HermesAPI) async throws {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if let jobID {
            try await api.updateJob(jobID, name: name, schedule: schedule.cron, prompt: prompt, deliver: deliver)
        } else {
            try await api.createJob(name: name, schedule: schedule.cron, prompt: prompt, deliver: deliver)
        }
    }

    var isComplete: Bool {
        guard ![name, prompt].contains(where: { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) else { return false }
        if rhythm == .weekly { return !days.isEmpty }
        return !schedule.cron.isEmpty
    }
}

private struct RoutineEditor: View {
    @State var draft: RoutineDraft
    let profiles: [String]
    /// Whether this bot's Mac can archive a routine's sessions.
    let canArchive: (String) -> Bool
    let saved: () async -> Void
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var saving = false
    @State private var errorText: String?

    private static let dayLetters = ["S", "M", "T", "W", "T", "F", "S"]
    private static let dayNames = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"]

    var body: some View {
        NavigationStack {
            Form {
                if draft.jobID == nil, profiles.count > 1 {
                    Picker("Bot", selection: $draft.profile) {
                        ForEach(profiles, id: \.self) { Text(store.displayName(handle: $0)).tag($0) }
                    }
                }
                Section("Name") {
                    TextField("Morning briefing", text: $draft.name)
                }
                Section {
                    Picker("Repeats", selection: $draft.rhythm) {
                        ForEach(RoutineDraft.Rhythm.allCases) { Text($0.rawValue).tag($0) }
                    }
                    switch draft.rhythm {
                    case .minutes:
                        Picker("Every", selection: $draft.every) {
                            ForEach([5, 10, 15, 20, 30, 45], id: \.self) { Text("\($0) minutes").tag($0) }
                        }
                        .onAppear { if ![5, 10, 15, 20, 30, 45].contains(draft.every) { draft.every = 30 } }
                    case .hours:
                        Picker("Every", selection: $draft.every) {
                            ForEach([1, 2, 3, 4, 6, 8, 12], id: \.self) { Text($0 == 1 ? "Hour" : "\($0) hours").tag($0) }
                        }
                        .onAppear { if ![1, 2, 3, 4, 6, 8, 12].contains(draft.every) { draft.every = 2 } }
                    case .daily, .weekdays:
                        DatePicker("At", selection: $draft.time, displayedComponents: .hourAndMinute)
                    case .weekly:
                        HStack(spacing: 6) {
                            ForEach(0..<7, id: \.self) { day in
                                let chosen = draft.days.contains(day)
                                Button {
                                    if chosen { draft.days.remove(day) } else { draft.days.insert(day) }
                                    Haptics.step()
                                } label: {
                                    Text(Self.dayLetters[day])
                                        .font(.system(size: scaled(15), weight: .semibold))
                                        .foregroundStyle(chosen ? Theme.pillText : Theme.primary)
                                        .frame(maxWidth: .infinity).frame(height: scaledHeight(38))
                                        .background(chosen ? Theme.pill : Theme.fill, in: Circle())
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel(Self.dayNames[day])
                                .accessibilityAddTraits(chosen ? .isSelected : [])
                            }
                        }
                        DatePicker("At", selection: $draft.time, displayedComponents: .hourAndMinute)
                    case .monthly:
                        Picker("On the", selection: $draft.monthDay) {
                            ForEach(1...28, id: \.self) { Text(RoutineSchedule.ordinal($0)).tag($0) }
                        }
                        .onAppear { if draft.monthDay > 28 { draft.monthDay = 28 } }
                        DatePicker("At", selection: $draft.time, displayedComponents: .hourAndMinute)
                    case .custom:
                        TextField("every 2 hours", text: $draft.custom)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                    }
                } header: {
                    Text("When")
                } footer: {
                    if draft.rhythm == .custom {
                        Text("Plain words such as \"every 2 hours\" or \"every monday 9am\", or a cron line. Times are in your \(Host.name)'s time zone.")
                    } else {
                        Text("\(draft.schedule.description). Times are in your \(Host.name)'s time zone.")
                    }
                }
                Section("Instructions") {
                    TextField("What should the bot do each time?", text: $draft.prompt, axis: .vertical).lineLimit(4...12)
                }
                Section {
                    Text(draft.chosenDelivery.words(profile: draft.profile) { store.displayName(handle: $0) })
                    if draft.delivery.isKept { Toggle("Send to \(botName)'s chat", isOn: $draft.movesToChat) }
                } header: {
                    Text("Where results go")
                } footer: {
                    Text(deliveryNote)
                }
                if canArchive(draft.profile) {
                    Section {
                        Toggle("Archive when done", isOn: $draft.archives)
                    } footer: {
                        Text("Each run's session is archived once it finishes, along with any it opened in other bots, such as a report that asks each of them. They're archived, not deleted.")
                    }
                }
                if let errorText { Section { Text(errorText).foregroundStyle(Theme.danger) } }
            }
            .navigationTitle(draft.jobID == nil ? "New Routine" : "Edit Routine")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(saving ? "Saving" : "Save") { save() }.disabled(!draft.isComplete || saving)
                }
            }
        }
    }

    private var botName: String { store.displayName(handle: draft.profile) }

    private var deliveryNote: String {
        let chat = "\(botName) reads each result and posts it there. To get a notification every time, turn this routine on in Settings, under Notifications."
        if draft.delivery.isKept {
            return draft.movesToChat ? chat : "Hermes saves each result, but it doesn't reach the chat or this \(Device.name)."
        }
        return draft.delivery.reachesChat(of: draft.profile) ? chat : "This was set in Hermes. Saving here doesn't change it."
    }

    private func save() {
        guard let api = store.api(for: draft.profile) else { return }
        saving = true
        errorText = nil
        let name = draft.name.trimmingCharacters(in: .whitespacesAndNewlines)
        Task {
            defer { saving = false }
            do {
                try await draft.send(to: api)
                // By name, since that's what a run's session is titled. A renamed routine moves the setting.
                let before = draft.originalName
                if let before, before != name, draft.archived { try await api.setTidy(routine: before, false) }
                if draft.archives != draft.archived || (draft.archives && before != name) {
                    try await api.setTidy(routine: name, draft.archives)
                }
                Haptics.success()
                await saved()
                dismiss()
            } catch {
                errorText = AppStore.friendly(error)
            }
        }
    }
}

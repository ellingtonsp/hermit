import SwiftUI

/// Settings → Morning brief: a routine on the bot you pick that writes the day's brief at a set time. Its
/// notification offers Call, which opens a call with that bot, already holding the brief, to talk it through.
/// It's an ordinary Hermes routine named "Morning brief", so it also shows in Routines.
struct MorningBriefView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var found: (profile: String, job: Job)?
    @State private var loading = true
    @State private var saving = false
    @State private var errorText: String?
    @State private var profile = ""
    @State private var time = MorningBrief.defaultTime
    @State private var weekdaysOnly = true

    static let name = "Morning brief"

    private var bots: [Bot] { store.bots.filter(\.usesBotChat) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 14) {
                    GlassCircleButton(systemName: "chevron.left", label: "Back") { dismiss() }
                    Text("Morning brief").font(.system(size: scaled(19)))
                    if saving { ProgressView() }
                }
                note("At the time you choose, a bot writes your day: what's on, what's waiting on you, what your bots did overnight, and anything your watch guide flags. Tap Call on its notification to talk it through.")
                if let errorText {
                    Text(errorText).font(.system(size: scaled(13))).foregroundStyle(Theme.danger).padding(.horizontal, 4)
                }
                if loading {
                    ProgressView().frame(maxWidth: .infinity).padding(.top, 60)
                } else {
                    SettingsCard {
                        ToggleRow(title: "Morning brief", subtitle: found == nil ? "Off" : "Comes from \(store.displayName(handle: found!.profile))",
                                  isOn: Binding(get: { found != nil }, set: { on in Task { on ? await save() : await remove() } }))
                    }
                    title("From")
                    SettingsCard {
                        ForEach(bots) { bot in
                            Button {
                                guard profile != bot.profile else { return }
                                profile = bot.profile
                                if found != nil { Task { await save() } }
                            } label: {
                                HStack(spacing: 12) {
                                    BotFace(bot: bot, size: 30)
                                    Text(bot.name).font(.system(size: scaled(17))).foregroundStyle(Theme.primary)
                                    Spacer()
                                    if profile == bot.profile {
                                        Image(systemName: "checkmark").font(.system(size: scaled(15), weight: .semibold))
                                    }
                                }
                                .padding(.horizontal, 18).padding(.vertical, 10)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            if bot.id != bots.last?.id { CardDivider() }
                        }
                    }
                    title("When")
                    SettingsCard {
                        DatePicker("Time", selection: changing($time), displayedComponents: .hourAndMinute)
                            .font(.system(size: scaled(18)))
                            .padding(.horizontal, 18).padding(.vertical, 8)
                        CardDivider()
                        SegmentRow(title: "Days") {
                            Picker("Days", selection: changing($weekdaysOnly)) {
                                Text("Weekdays").tag(true)
                                Text("Every day").tag(false)
                            }
                        }
                    }
                    if IncomingCalls.isSupported {
                        SettingsCard {
                            ToggleRow(title: "Call me with it", subtitle: "The bot rings you when the brief is ready, to talk it through.",
                                      isOn: Binding(get: { store.isRoutineRinging(profile, Self.name) },
                                                    set: { store.setRoutineRinging($0, profile: profile, routine: Self.name) }))
                        }
                        .disabled(found == nil || elsewhere != nil)
                    }
                    if let elsewhere {
                        note("This brief goes to: \(elsewhere). It can't notify you here or call you from there. To bring it to the bot's chat, turn it off and on again.")
                    }
                    note("Times are in your \(Host.name)'s time zone. The bot uses its own connectors, such as your calendar and mail, to write it.")
                }
            }
            .padding(16)
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
        }
        .foregroundStyle(Theme.primary)
        .background(Theme.surface)
        .toolbar(.hidden, for: .navigationBar)
        .task { await load() }
    }

    /// Where the brief goes, when that isn't its bot's chat.
    private var elsewhere: String? {
        guard let found else { return nil }
        let delivery = RoutineDelivery(found.job.deliver)
        return delivery.reachesChat(of: found.profile) ? nil : delivery.words(profile: found.profile, name: store.displayName(handle:))
    }

    /// Saves what someone picks. Watching the value instead also saved when the page filled itself in.
    private func changing<Value: Equatable>(_ value: Binding<Value>) -> Binding<Value> {
        Binding(get: { value.wrappedValue }, set: { new in
            guard new != value.wrappedValue else { return }
            value.wrappedValue = new
            if found != nil { Task { await save() } }
        })
    }

    /// Finds the routine on whichever bot has it.
    private func load() async {
        defer { loading = false }
        for bot in bots {
            guard let api = store.api(for: bot.profile), let jobs = try? await api.jobs(),
                  let job = jobs.first(where: { $0.name == Self.name }) else { continue }
            found = (bot.profile, job)
            profile = bot.profile
            if let parsed = MorningBrief.read(job.scheduleText) {
                time = parsed.time
                weekdaysOnly = parsed.weekdaysOnly
            }
            do {
                if try await MorningBrief.mend(job, api: api),
                   let mended = try await api.jobs().first(where: { $0.id == job.id }) { found = (bot.profile, mended) }
            } catch {
                errorText = AppStore.friendly(error)
            }
            return
        }
        profile = bots.first(where: { $0.profile == "chief-of-staff" })?.profile ?? bots.first?.profile ?? ""
    }

    private func save() async {
        guard let api = store.api(for: profile) else {
            errorText = "Pick a bot paired on this \(Device.name)."
            return
        }
        saving = true
        errorText = nil
        defer { saving = false }
        let schedule = MorningBrief.cron(time: time, weekdaysOnly: weekdaysOnly)
        do {
            // Moving it to another bot takes it off the first one, so there's only ever one brief, and its call
            // comes from the new bot.
            if let found, found.profile != profile {
                try await store.api(for: found.profile)?.deleteJob(found.job.id)
                self.found = nil
                if store.isRoutineRinging(found.profile, Self.name) {
                    store.setRoutineRinging(false, profile: found.profile, routine: Self.name)
                    store.setRoutineRinging(true, profile: profile, routine: Self.name)
                }
            }
            if let found {
                try await api.updateJob(found.job.id, schedule: schedule)
            } else {
                // Into the bot's chat, so it notifies with Call. A routine made over the API otherwise stays in Hermes.
                try await api.createJob(name: Self.name, schedule: schedule, prompt: MorningBrief.prompt,
                                        deliver: MorningBrief.deliver)
            }
            if let job = try await api.jobs().first(where: { $0.name == Self.name }) { found = (profile, job) }
        } catch {
            errorText = AppStore.friendly(error)
        }
    }

    private func remove() async {
        guard let found else { return }
        saving = true
        defer { saving = false }
        do {
            try await store.api(for: found.profile)?.deleteJob(found.job.id)
            self.found = nil
        } catch {
            errorText = AppStore.friendly(error)
        }
    }

    private func title(_ text: String) -> some View {
        Text(text).font(.system(size: scaled(14))).foregroundStyle(Theme.tertiary).padding(.leading, 18).padding(.bottom, -10)
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.system(size: scaled(13))).foregroundStyle(Theme.secondary).padding(.horizontal, 4)
    }
}

/// The brief's routine: what it asks the bot, and when it runs.
enum MorningBrief {
    /// Hermes's name for "post the result in the bot's chat".
    static let deliver = RoutineDelivery.chat

    static let prompt = """
    Write my morning brief for today, to be read on my phone and talked through on a call. Use your own tools \
    to look: today's calendar, anything waiting on me (open questions, drafts, approvals), what you and my other \
    bots did since yesterday evening, and anything my watch guide asks you to look out for (read it with \
    hermit_watch). Lead with what matters most today. Plain sentences, under 150 words, no headings or \
    greetings. If there's nothing worth saying about one of those, leave it out. Contact no one while writing it. \
    Always write the brief, even on a quiet day, when one sentence saying so is enough. Never answer [SILENT].
    """

    /// What older builds asked, word for word. Anything else is somebody's own, and stays. When `prompt` changes, the one
    /// it replaces joins these.
    static let shippedBefore: Set<String> = ["""
    Write my morning brief for today, to be read on my phone and talked through on a call. Use your own tools \
    to look: today's calendar, anything waiting on me (open questions, drafts, approvals), what you and my other \
    bots did since yesterday evening, and anything my watch guide asks you to look out for (read it with \
    hermit_watch). Lead with what matters most today. Plain sentences, under 150 words, no headings or \
    greetings. If there's nothing worth saying about one of those, leave it out. Contact no one while writing it.
    """]

    /// Puts right a brief an older build made, and says whether it had to. Builds 29 and 30 gave it no delivery, so it
    /// never reached the chat or notified, and before build 32 a quiet day could answer [SILENT] and send nothing.
    /// Its schedule, instructions someone wrote, and a delivery someone chose, such as Telegram, stay as they are.
    static func mend(_ job: Job, api: HermesAPI) async throws -> Bool {
        let old = job.prompt.map { shippedBefore.contains($0.trimmingCharacters(in: .whitespacesAndNewlines)) } ?? false
        let kept = RoutineDelivery(job.deliver).isKept
        guard old || kept else { return false }
        try await api.updateJob(job.id, prompt: old ? prompt : nil, deliver: kept ? deliver : nil)
        return true
    }

    /// The brief already set up, on whichever paired bot has it.
    @MainActor static func existing(in store: AppStore) async -> (profile: String, job: Job)? {
        for bot in store.bots where bot.usesBotChat {
            if let job = try? await store.api(for: bot.profile)?.jobs().first(where: { $0.name == MorningBriefView.name }) {
                return (bot.profile, job)
            }
        }
        return nil
    }

    /// When the next one comes, by this device's clock.
    static func next(time: Date, weekdaysOnly: Bool, after now: Date = .now, calendar: Calendar = .current) -> Date? {
        let clock = calendar.dateComponents([.hour, .minute], from: time)
        var from = now
        for _ in 0..<7 {
            guard let day = calendar.nextDate(after: from, matching: clock, matchingPolicy: .nextTime) else { return nil }
            if !weekdaysOnly || !calendar.isDateInWeekend(day) { return day }
            from = day
        }
        return nil
    }

    /// "today at 7:30 AM", "tomorrow at 7:30 AM", "Monday at 7:30 AM".
    static func words(for date: Date, now: Date = .now, calendar: Calendar = .current) -> String {
        let clock = date.formatted(date: .omitted, time: .shortened)
        if calendar.isDate(date, inSameDayAs: now) { return "today at \(clock)" }
        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: now), calendar.isDate(date, inSameDayAs: tomorrow) { return "tomorrow at \(clock)" }
        return "\(date.formatted(.dateTime.weekday(.wide))) at \(clock)"
    }

    static var defaultTime: Date {
        Calendar.current.date(bySettingHour: 7, minute: 30, second: 0, of: Date()) ?? Date()
    }

    static func cron(time: Date, weekdaysOnly: Bool) -> String {
        let parts = Calendar.current.dateComponents([.hour, .minute], from: time)
        return "\(parts.minute ?? 30) \(parts.hour ?? 7) * * \(weekdaysOnly ? "1-5" : "*")"
    }

    /// The time and days back out of a schedule this screen made, or nil for one changed elsewhere.
    static func read(_ expression: String) -> (time: Date, weekdaysOnly: Bool)? {
        switch RoutineSchedule.parse(expression) {
        case .weekdays(let hour, let minute):
            return (Calendar.current.date(bySettingHour: hour, minute: minute, second: 0, of: Date()) ?? Date(), true)
        case .daily(let hour, let minute):
            return (Calendar.current.date(bySettingHour: hour, minute: minute, second: 0, of: Date()) ?? Date(), false)
        default:
            return nil
        }
    }
}

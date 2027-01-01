import SwiftUI

/// The model that writes Tidings and every summary, chosen in either's settings.
struct TidingsModelCard: View {
    let tidings: Tidings
    let models: [ConfiguredModel]
    let pick: (ConfiguredModel?) -> Void

    var body: some View {
        SettingsCard {
            row("Same as your default", detail: tidings.defaultModel?.model, choice: nil)
            ForEach(models, id: \.self) { model in
                CardDivider()
                row(model.model, detail: model.provider, choice: model)
            }
        }
    }

    private func row(_ name: String, detail: String?, choice: ConfiguredModel?) -> some View {
        Button { pick(choice) } label: {
            HStack {
                SettingsRow(title: name, subtitle: detail, showsChevron: false)
                if tidings.model == choice {
                    Image(systemName: "checkmark").font(.system(size: scaled(15), weight: .semibold)).padding(.trailing, 18)
                }
            }
        }
        .buttonStyle(.plain)
    }
}

/// Tidings is off until it's switched on here, and reads nothing until a bot is switched on below.
/// The Mac holds these switches and enforces them, so every device shows the same ones.
struct TidingsSettingsView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var choices = SavedChoices<Tidings>()
    @State private var models: [ConfiguredModel] = []
    @State private var loadProblem: String?
    @State private var mapsApp = TidingsOpen.maps
    @State private var calendarApp = TidingsOpen.calendar

    private var api: HermesAPI? { store.bridgeAPI }
    private var tidings: Tidings? { choices.shown }
    private var errorText: String? { choices.problem ?? loadProblem }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 14) {
                    GlassCircleButton(systemName: "chevron.left", label: "Back") { dismiss() }
                    Text("Tidings").font(.system(size: scaled(19)))
                    if choices.isSaving { ProgressView() }
                }
                if let errorText {
                    Text(errorText).font(.system(size: scaled(13))).foregroundStyle(Theme.danger).padding(.horizontal, 4)
                    if tidings == nil {
                        Button("Try again") {
                            loadProblem = nil
                            Task { await load() }
                        }
                        .font(.system(size: scaled(15), weight: .semibold))
                        .padding(.horizontal, 4)
                    }
                }
                if let tidings {
                    SettingsCard {
                        ToggleRow(title: "Tidings", subtitle: "A feed of suggestions and things worth noticing, beside your inbox",
                                  isOn: toggle(\.on, "on"))
                    }
                    if !tidings.on {
                        // What someone reads who came here to find out what it is.
                        note("Twice a day, or at times you pick, a bot of its own reads the chats you choose and leaves cards here: a step you said you'd take, a clash coming up, something worth reading. It also reads what's on in Watching. It reads nothing while it's off here, and it can't send or change anything.")
                    }
                    if tidings.on {
                        note("Tidings has its own bot. It reads the chats and sources below, and Health and Places while they're on in Watching. What it reads goes to the model below, which may be online. It can't send or change anything: a card's button asks one of your bots, in its chat. These settings are for every device.")
                        title("Chats")
                        SettingsCard {
                            let profiles = store.profiles(also: tidings.allowed)
                            ForEach(profiles, id: \.self) { profile in
                                ToggleRow(title: store.displayName(handle: profile), subtitle: store.absence(of: profile), isOn: allowed(profile))
                                if profile != profiles.last { CardDivider() }
                            }
                        }
                        title("Other sources")
                        SettingsCard {
                            ToggleRow(title: "Calendar", subtitle: "The next two weeks, from whichever device sent them last",
                                      isOn: source(\.calendar, "calendar", .event, Integrations.calendar))
                            CardDivider()
                            ToggleRow(title: "Reminders", subtitle: "The ones still open, from whichever device sent them last", isOn: source(\.reminders, "reminders", .reminder, Integrations.reminders))
                            CardDivider()
                            ToggleRow(title: "Search the web", subtitle: "For links and ideas. Searches can include details from what it reads.",
                                      isOn: toggle(\.web, "web"))
                        }
                        // A Mac whose bridge is older has none of these, so they'd be switches that do nothing.
                        if tidings.kinds != nil { more(tidings) }
                        title("Model")
                        TidingsModelCard(tidings: tidings, models: models) { choice in
                            change(Tidings.modelFields(choice)) { $0.model = choice }
                        }
                    }
                } else if errorText == nil {
                    ProgressView().frame(maxWidth: .infinity).padding(.top, 60)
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

    private static let kinds = [("action", "To-dos"), ("followup", "Follow-ups"), ("headsup", "Conflicts and deadlines"),
                                ("trip", "Trips"), ("link", "Reading")]

    /// What it writes, what a card's buttons do, how much and when, and what's kept of your thumbs.
    @ViewBuilder private func more(_ tidings: Tidings) -> some View {
        title("Card types")
        SettingsCard {
            ForEach(Self.kinds, id: \.0) { kind in
                ToggleRow(title: kind.1, subtitle: nil, isOn: writes(kind.0))
                CardDivider()
            }
            ToggleRow(title: "Bot actions", subtitle: "Cards can carry a button that sends a request to one of your bots",
                      isOn: toggle(\.asks, "asks"))
        }
        if tidings.layout != nil {
            title("Feed")
            SettingsCard {
                choiceRow("Layout", subtitle: "Grouped puts to-dos first and folds the rest",
                          options: [("grouped", "Grouped"), ("single", "One list")], current: tidings.layout ?? "grouped") { choice in
                    change(["layout": choice]) { $0.layout = choice }
                }
                CardDivider()
                ToggleRow(title: "Clear past cards", subtitle: "A card leaves once its meeting or event is over",
                          isOn: toggle(\.clearPast, "clearPast"))
            }
        }
        title("Instructions")
        SettingsCard {
            // Tidings' instructions are the watch guide now, shared with everything that watches for you.
            NavigationLink { WatchGuideView() } label: {
                SettingsRow(title: "Watch guide", subtitle: (tidings.guide ?? "").isEmpty
                            ? "What to flag and what to skip" : tidings.guide)
            }
            .buttonStyle(.plain)
        }
        note("Included in every run, with lines your bots suggested and you accepted. Overrides Tidings\u{2019} defaults.")
        if tidings.live != nil {
            title("As it happens")
            SettingsCard {
                ToggleRow(title: "Notice as it happens", subtitle: "Every few minutes, new mail and calendar changes are checked against your watch guide. Only what matters becomes a card, and only what can't wait sends a notification.",
                          isOn: Binding(get: { tidings.live ?? false },
                                        set: { value in change(["live": value]) { $0.live = value } }))
                if tidings.live == true {
                    CardDivider()
                    NavigationLink { WatchingView() } label: {
                        SettingsRow(title: "Watching", subtitle: "Reads Mail and Google Calendar, when they're on there")
                    }
                    .buttonStyle(.plain)
                }
                if let muted = tidings.muted, !muted.isEmpty {
                    CardDivider()
                    Menu {
                        Section("Allow again") {
                            ForEach(muted, id: \.self) { sender in
                                Button(sender) { change(["unmute": sender]) { $0.muted?.removeAll { $0 == sender } } }
                            }
                        }
                    } label: {
                        SettingsRow(title: "Muted senders", subtitle: "Their mail never becomes a card",
                                    value: "\(muted.count)", showsChevron: false)
                    }
                    .buttonStyle(.plain)
                }
            }
            note("At most six notifications in 24 hours, and none from 10 PM to 7 AM on your \(Host.name)'s clock. Cards still arrive. Checking something new uses the model below.")
        }
        if let prep = tidings.prep {
            title("Meeting prep")
            SettingsCard {
                ToggleRow(title: "Meeting prep", subtitle: "A card before a meeting with guests: who it's with, and what recent mail with them was about",
                          isOn: Binding(get: { tidings.prep ?? false },
                                        set: { value in change(["prep": value]) { $0.prep = value } }))
                if prep {
                    CardDivider()
                    SegmentRow(title: "How long before") {
                        Picker("How long before", selection: Binding(
                            get: { tidings.prepMinutes ?? 15 },
                            set: { value in change(["prepMinutes": value]) { $0.prepMinutes = value } })) {
                            ForEach([5, 10, 15, 30], id: \.self) { Text("\($0) min").tag($0) }
                        }
                    }
                    CardDivider()
                    NavigationLink { WatchingView() } label: {
                        SettingsRow(title: "Watching", subtitle: "Needs Google Calendar on. Turn on Mail too for what recent mail was about.")
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        title("Buttons")
        SettingsCard {
            choiceRow("Primary button", subtitle: "Highlighted when a card has more than one",
                      options: [("ask", "Ask the bot"), ("open", "Open the item")], current: tidings.lead ?? "ask") { choice in
                change(["lead": choice]) { $0.lead = choice }
            }
            CardDivider()
            choiceRow("Chat about this", subtitle: "The bot that answers for cards from Calendar and Reminders",
                      options: [("", "None")] + store.profiles(also: []).map { ($0, store.displayName(handle: $0)) }, current: tidings.chat ?? "") { choice in
                change(["chat": choice.isEmpty ? NSNull() : choice]) { $0.chat = choice.isEmpty ? nil : choice }
            }
            CardDivider()
            choiceRow("Maps app", subtitle: "On this device", options: TidingsOpen.mapsApps, current: mapsApp) { choice in
                TidingsOpen.maps = choice
                mapsApp = choice
            }
            CardDivider()
            choiceRow("Calendar app", subtitle: "On this device", options: TidingsOpen.calendarApps, current: calendarApp) { choice in
                TidingsOpen.calendar = choice
                calendarApp = choice
            }
        }
        title("Schedule")
        SettingsCard {
            choiceRow("Cards per run", subtitle: "Maximum", options: (1...10).map { ($0, "\($0)") }, current: tidings.limit ?? 6) { choice in
                change(["limit": choice]) { $0.limit = choice }
            }
            CardDivider()
            choiceRow("Chat history", subtitle: "How far back each run reads",
                      options: [1, 2, 3, 5, 7, 10, 14].map { ($0, $0 == 1 ? "1 day" : "\($0) days") }, current: tidings.days ?? 7) { choice in
                change(["days": choice]) { $0.days = choice }
            }
            let hours = tidings.hours ?? []
            ForEach(hours, id: \.self) { hour in
                CardDivider()
                Menu {
                    ForEach((0...23).filter { $0 == hour || !hours.contains($0) }, id: \.self) { other in
                        Button(Self.clock(other)) { setHours(hours.map { $0 == hour ? other : $0 }) }
                    }
                    if hours.count > 1 {
                        Button("Remove", role: .destructive) { setHours(hours.filter { $0 != hour }) }
                    }
                } label: {
                    SettingsRow(title: "Run time", value: Self.clock(hour), showsChevron: false)
                }
                .buttonStyle(.plain)
            }
            if hours.count < 4, let next = [7, 12, 16, 20].first(where: { !hours.contains($0) }) {
                CardDivider()
                Button { setHours(hours + [next]) } label: {
                    SettingsRow(title: "Add run time", showsChevron: false)
                }
                .buttonStyle(.plain)
            }
        }
        if tidings.pictures != nil {
            title("Pictures")
            SettingsCard {
                ToggleRow(title: "Card pictures", subtitle: "A small picture on a card when it helps: a clash, a date, a number that moved, a choice",
                          isOn: toggle(\.pictures, "pictures"))
                CardDivider()
                ToggleRow(title: "Background photos", subtitle: "A faded photo behind a trip, a place you're going to or a person",
                          isOn: toggle(\.photos, "photos"))
                if tidings.photos != false {
                    CardDivider()
                    ToggleRow(title: "Photos from links", subtitle: "The page's own photo, fetched by your \(Host.name)",
                              isOn: toggle(\.photoLinks, "photoLinks"))
                    CardDivider()
                    ToggleRow(title: "Maps", subtitle: "A street or map view of the place, made on this device",
                              isOn: toggle(\.photoMaps, "photoMaps"))
                    CardDivider()
                    ToggleRow(title: "Google contact photos", subtitle: "From your Google Contacts, fetched by your \(Host.name)",
                              isOn: toggle(\.photoGoogle, "photoGoogle"))
                    CardDivider()
                    ToggleRow(title: "Contacts photos", subtitle: "From the Contacts on this device, when Google has none",
                              isOn: toggle(\.photoContacts, "photoContacts"))
                }
            }
            note("Switching a source off stops it on your \(Host.name) too.")
        }
        title("Feedback")
        SettingsCard {
            ToggleRow(title: "Thumbs", subtitle: "Rate cards. Ratings are kept on your \(Host.name).", isOn: toggle(\.thumbs, "thumbs"))
            CardDivider()
            if tidings.thumbs != false, tidings.learns != nil {
                ToggleRow(title: "Learn from thumbs", subtitle: "Recent ratings, with card titles and your notes, go to the model so it picks better",
                          isOn: toggle(\.learns, "learns"))
                CardDivider()
            }
            choiceRow("Keep run data", subtitle: "What each run read. Ratings are kept either way.",
                      options: [(0, "Never"), (30, "30 days"), (60, "60 days"), (180, "6 months"), (365, "A year")],
                      current: tidings.keep ?? 60) { choice in
                change(["keep": choice]) { $0.keep = choice }
            }
        }
    }

    private static func clock(_ hour: Int) -> String {
        let time = Calendar.current.date(bySettingHour: hour, minute: 0, second: 0, of: .now) ?? .now
        return time.formatted(date: .omitted, time: .shortened)
    }

    private func setHours(_ hours: [Int]) {
        let sorted = Array(Set(hours)).sorted()
        change(["hours": sorted]) { $0.hours = sorted }
    }

    /// A row that shows what's chosen and offers the other choices when tapped.
    private func choiceRow<Value: Hashable>(_ title: String, subtitle: String? = nil, options: [(Value, String)], current: Value,
                                            pick: @escaping (Value) -> Void) -> some View {
        Menu {
            ForEach(options, id: \.0) { option in
                Button { pick(option.0) } label: {
                    if option.0 == current { Label(option.1, systemImage: "checkmark") } else { Text(option.1) }
                }
            }
        } label: {
            SettingsRow(title: title, subtitle: subtitle, value: options.first { $0.0 == current }?.1, showsChevron: false)
        }
        .buttonStyle(.plain)
    }

    private func writes(_ kind: String) -> Binding<Bool> {
        Binding(get: { tidings?.kinds?.contains(kind) ?? true },
                set: { value in
                    change({ ["kinds": $0.kinds ?? []] }) {
                        var kinds = Set($0.kinds ?? Self.kinds.map(\.0))
                        if value { kinds.insert(kind) } else { kinds.remove(kind) }
                        $0.kinds = Self.kinds.map(\.0).filter(kinds.contains)
                    }
                })
    }

    private func toggle(_ path: WritableKeyPath<Tidings, Bool?>, _ name: String) -> Binding<Bool> {
        Binding(get: { tidings?[keyPath: path] ?? true },
                set: { value in change([name: value]) { $0[keyPath: path] = value } })
    }

    private func title(_ text: String) -> some View {
        Text(text).font(.system(size: scaled(14))).foregroundStyle(Theme.tertiary).padding(.leading, 18).padding(.bottom, -10)
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.system(size: scaled(13))).foregroundStyle(Theme.secondary).padding(.horizontal, 4)
    }

    private func toggle(_ path: WritableKeyPath<Tidings, Bool>, _ name: String) -> Binding<Bool> {
        Binding(get: { tidings?[keyPath: path] ?? false },
                set: { value in change([name: value]) { $0[keyPath: path] = value } })
    }

    /// Calendar and Reminders live on your devices, so switching one on asks this device for access and
    /// sends what it has. Each device with access sends its own, and the latest is what Tidings reads.
    private func source(_ path: WritableKeyPath<Tidings, Bool>, _ name: String, _ kind: AppleItems.Kind, _ integration: String) -> Binding<Bool> {
        Binding(get: { tidings?[keyPath: path] ?? false },
                set: { value in
                    guard value else { return change([name: false]) { $0[keyPath: path] = false } }
                    Task {
                        guard Integrations.isOn(integration), await AppleItems.shared.requestAccess(kind) else {
                            let name = kind == .event ? "Calendar" : "Reminders"
                            choices.problem = Integrations.isOn(integration)
                                ? "Hermit can't read \(name). Allow it for Hermit in the Settings app."
                                : "Turn on \(name) under Integrations in Hermit's settings first."
                            return
                        }
                        change([name: true]) { $0[keyPath: path] = true }
                    }
                })
    }

    private func allowed(_ profile: String) -> Binding<Bool> {
        Binding(get: { tidings?.allowed.contains(profile) ?? false },
                set: { value in
                    change({ ["allowed": $0.allowed] }) {
                        $0.allowed = $0.allowed.filter { $0 != profile }
                        if value { $0.allowed.append(profile) }
                    }
                })
    }

    private func change(_ fields: [String: Any], _ apply: @escaping (inout Tidings) -> Void) {
        change({ _ in fields }, apply)
    }

    /// Shows the change at once, then takes the Mac's word for how things stand. A list is sent as it will be, so it's
    /// read from the settings at the time.
    private func change(_ fields: @escaping (Tidings) -> [String: Any], _ apply: @escaping (inout Tidings) -> Void) {
        guard let api else { return }
        loadProblem = nil
        choices.change(apply) { next in
            let latest = try await api.changeTidings((try? JSONSerialization.data(withJSONObject: fields(next))) ?? Data())
            store.take(latest)
            Task { await store.sendTidingsContext(now: true) }
            return latest
        }
    }

    private func load() async {
        // Without this the page spun forever.
        guard let api else {
            loadProblem = "Pair Hermes first."
            return
        }
        do {
            try await choices.read {
                let latest = try await api.tidings()
                store.take(latest)
                return latest
            }
            await store.sendTidingsContext()
            models = (try? await api.configuredModels()) ?? []
        } catch {
            // Only "not found", or an answer missing what the app needs, means an older bridge. Anything
            // else said so too, which sent the owner to update a bridge that was only out of reach.
            loadProblem = (error as? APIError)?.status == 404 || error is DecodingError
                ? "Update the Hermit plugin on your \(Host.name) first." : AppStore.friendly(error)
        }
    }
}

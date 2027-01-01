import PhotosUI
import SwiftUI

/// New bots and side chats use the shape editor, each saying which it makes. A main bot's profile lives in Hermes.
struct BotSheet: View {
    let mode: BotEditorMode

    var body: some View {
        if case .edit(let bot) = mode, bot.usesBotChat {
            BotProfileView(bot: bot)
        } else {
            BotEditorView(mode: mode)
        }
    }
}

struct BotProfileView: View {
    let bot: Bot
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var details: BotDetails?
    @State private var growth: BotGrowth?
    @State private var helperJobs: [HelperJobs.Job] = []
    @State private var jobs: [Job] = []
    @State private var name = ""
    @State private var about = ""
    @State private var loading = true
    @State private var saving = false
    @State private var errorText: String?
    @State private var showFaces = false
    @State private var showHistory = false
    @State private var showRoutines = false
    @State private var showFullPersonality = false

    private var api: HermesAPI? { store.api(for: bot.profile) }
    private var currentBot: Bot { store.bots.first { $0.id == bot.id } ?? bot }

    private var voiceLabel: String {
        let billing = UserDefaults.standard.string(forKey: "voiceBilling") ?? VoiceCatalog.defaultBilling
        let voice = VoiceCatalog.voice(for: currentBot, billing: billing).capitalized
        return currentBot.voices?[billing] == nil ? "\(voice) (default)" : voice
    }

    private var currentName: String { details?.title ?? Bot.displayName(for: bot.profile) }

    private var hasChanges: Bool {
        guard details != nil else { return false }
        return name.trimmingCharacters(in: .whitespaces) != currentName
            || about.trimmingCharacters(in: .whitespacesAndNewlines) != (details?.description ?? "")
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    HStack {
                        GlassCircleButton(systemName: "xmark", label: "Close") { dismiss() }
                        Spacer()
                        if hasChanges {
                            Button(action: save) {
                                Group {
                                    if saving {
                                        ProgressView().tint(Theme.pillText)
                                    } else {
                                        Text("Save").font(.system(size: scaled(16), weight: .medium))
                                    }
                                }
                                .foregroundStyle(Theme.pillText)
                                .padding(.horizontal, 22)
                                .frame(height: scaledHeight(40))
                                .background(Theme.pill, in: Capsule())
                            }
                            .buttonStyle(.plain)
                            .disabled(saving)
                        }
                    }
                    hero
                    if let errorText { Text(errorText).font(.system(size: scaled(13))).foregroundStyle(Theme.danger) }
                    if loading { ProgressView().frame(maxWidth: .infinity).padding(.top, 30) }
                    if let details { sections(details) }
                }
                .padding(16)
            }
            .foregroundStyle(Theme.primary)
            .background(Theme.surface)
            .toolbar(.hidden, for: .navigationBar)
            .scrollDismissesKeyboard(.interactively)
        }
        .presentationCornerRadius(40)
        .task { await load() }
        .sheet(isPresented: $showFaces) { FacePickerView(bot: bot).environment(store) }
        .sheet(isPresented: $showHistory) { HistoryView(bot: bot).environment(store) }
        .sheet(isPresented: $showRoutines) { RoutinesView().environment(store) }
    }

    private var hero: some View {
        VStack(spacing: 16) {
            Button { showFaces = true } label: {
                BotFace(bot: bot, size: 132)
                    .overlay(alignment: .bottomTrailing) {
                        Image(systemName: "pencil")
                            .font(.system(size: scaled(14), weight: .semibold))
                            .foregroundStyle(Theme.pillText)
                            .frame(width: 32, height: 32)
                            .background(Theme.pill, in: Circle())
                    }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Change face")

            TextField("Name", text: $name)
                .font(.system(size: scaled(24), weight: .semibold))
                .multilineTextAlignment(.center)
            Text(bot.profile)
                .font(.system(size: scaled(14), design: .monospaced))
                .foregroundStyle(Theme.tertiary)
            TextField("What does this bot do?", text: $about, axis: .vertical)
                .font(.system(size: scaled(16)))
                .foregroundStyle(Theme.secondary)
                .multilineTextAlignment(.center)
                .lineLimit(1...6)
        }
        .frame(maxWidth: .infinity)
    }

    private var voiceControls: some View {
        let prefs = store.voicePrefs(for: bot.profile)
        return VStack(alignment: .leading, spacing: 14) {
            Toggle("Voice calls", isOn: Binding(
                get: { prefs.calls },
                set: { store.setVoicePrefs(VoicePrefs(calls: $0, shareContext: prefs.shareContext), profile: bot.profile) }))
            Toggle(isOn: Binding(
                get: { prefs.calls && prefs.shareContext },
                set: { store.setVoicePrefs(VoicePrefs(calls: prefs.calls, shareContext: $0), profile: bot.profile) })) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Share chat with voice")
                    Text("A call starts knowing your recent messages, what this bot is doing, its character, and its memory of you. An online voice service gets all of that. Off, it gets what's said on the call, what the bot wrote when it calls you, and what the bot asks you or reports during the call.")
                        .font(.system(size: scaled(13)))
                        .foregroundStyle(Theme.secondary)
                }
            }
            .disabled(!prefs.calls)
            if Integrations.isOn(Integrations.nextMessage) {
                Toggle(isOn: Binding(
                    get: { store.suggestsNext(bot.profile) },
                    set: { store.setSuggestsNext($0, profile: bot.profile) })) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Suggested messages")
                        Text("After a reply, the empty box offers what you might send next.")
                            .font(.system(size: scaled(13)))
                            .foregroundStyle(Theme.secondary)
                    }
                }
            }
        }
        .font(.system(size: scaled(16)))
        .padding(16)
        .background(Theme.surfaceRaised, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
    }

    @ViewBuilder
    private func sections(_ details: BotDetails) -> some View {
        HStack(spacing: 0) {
            stat(details.stats.sessions.formatted(), "Chats")
            stat(details.stats.messages.formatted(), "Messages")
            stat(details.stats.tokens.formatted(.number.notation(.compactName)), "Tokens")
            stat(details.stats.cost.formatted(.currency(code: "USD").precision(.fractionLength(0))), "Cost")
        }
        .padding(.vertical, 14)
        .background(Theme.surfaceRaised, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        voiceControls

        title("Runs on")
        SettingsCard {
            NavigationLink {
                ModelPickerView(scope: .bot(bot.profile), current: details.model) {
                    Task { await load() }
                }
            } label: {
                SettingsRow(title: "Model", value: details.model ?? "Default")
            }
            .buttonStyle(.plain)
            CardDivider()
            SettingsRow(title: "Provider", value: details.provider?.capitalized ?? "Default", showsChevron: false)
            CardDivider()
            let billing = UserDefaults.standard.string(forKey: "voiceBilling") ?? VoiceCatalog.defaultBilling
            if VoiceCatalog.picksVoices(billing) {
                NavigationLink { VoicePickerView(bot: currentBot) } label: {
                    SettingsRow(title: "Call voice", value: voiceLabel)
                }
                .buttonStyle(.plain)
            } else {
                SettingsRow(title: "Call voice", value: VoiceCatalog.fixedVoice(for: billing), showsChevron: false)
            }
            if Integrations.isOn(Integrations.calendar) {
                CardDivider()
                NavigationLink { BotCalendarView(kind: .event, bot: currentBot) } label: {
                    SettingsRow(title: "Calendar", value: BotCalendarView.label(kind: .event, profile: bot.profile))
                }
                .buttonStyle(.plain)
            }
            if Integrations.isOn(Integrations.reminders) {
                CardDivider()
                NavigationLink { BotCalendarView(kind: .reminder, bot: currentBot) } label: {
                    SettingsRow(title: "Reminders list", value: BotCalendarView.label(kind: .reminder, profile: bot.profile))
                }
                .buttonStyle(.plain)
            }
            CardDivider()
            SettingsRow(title: "Gateway", value: details.standalone ? "Standalone" : "Shared", showsChevron: false)
        }

        if let growth, !growth.events.isEmpty || !growth.topSkills.isEmpty || growth.memory != nil {
            title("Growing")
            SettingsCard {
                VStack(alignment: .leading, spacing: 12) {
                    let learned = growth.events.filter { $0.kind == "learned" }.count
                    let improved = growth.events.count - learned
                    if !growth.events.isEmpty {
                        let summary = [learned > 0 ? "learned \(learned) new skill\(learned == 1 ? "" : "s")" : nil,
                                       improved > 0 ? "improved \(improved)" : nil].compactMap { $0 }.joined(separator: ", ")
                        Text(summary.prefix(1).uppercased() + summary.dropFirst() + " this month")
                            .font(.system(size: scaled(17)))
                        ForEach(growth.events.prefix(4), id: \.self) { event in
                            Label {
                                Text("\(Growth.readable(event.name)) · \(Date(timeIntervalSince1970: event.at).formatted(.relative(presentation: .named)))")
                            } icon: {
                                Image(systemName: event.kind == "learned" ? "sparkles" : "wand.and.stars")
                            }
                            .font(.system(size: scaled(14)))
                            .foregroundStyle(Theme.secondary)
                        }
                    }
                    if !growth.topSkills.isEmpty {
                        Text("Reaches for most").font(.system(size: scaled(14))).foregroundStyle(Theme.tertiary)
                        chips(growth.topSkills.map { "\(Growth.readable($0.name)) ×\($0.uses)" })
                    }
                    if let memory = growth.memory {
                        NavigationLink { MemoryView(bot: currentBot) } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text("Memory").font(.system(size: scaled(14))).foregroundStyle(Theme.tertiary)
                                Spacer()
                                Text(memory.percent > 100 ? "Over its limit, \(memory.percent)%" : memory.percent >= 90 ? "\(memory.percent)% full, time to tidy" : "\(memory.percent)% full")
                                    .font(.system(size: scaled(14))).foregroundStyle(memory.percent >= 90 ? Theme.danger : Theme.secondary)
                            }
                            ProgressView(value: Double(min(memory.percent, 100)), total: 100)
                                .tint(memory.percent >= 90 ? Theme.danger : Theme.primary)
                            Text("See what it remembers").font(.system(size: scaled(13), weight: .medium)).foregroundStyle(Theme.secondary)
                        }
                        .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(18)
            }
        }

        if !helperJobs.isEmpty {
            title("Helpers today")
            SettingsCard {
                ForEach(helperJobs) { job in
                    NavigationLink { HelperJobView(bot: currentBot, jobID: job.id) } label: {
                        SettingsRow(title: HelperJobs.headline(job.goal),
                                    subtitle: "\(HelperJobs.describe(job.status)) · \(job.startedAt.formatted(date: .omitted, time: .shortened))")
                    }
                    .buttonStyle(.plain)
                    if job != helperJobs.last { CardDivider() }
                }
            }
        }

        if !details.platforms.isEmpty || !details.stats.sources.isEmpty {
            title("Reachable on")
            chips(["iPhone"] + details.platforms.map(\.capitalized))
        }

        title("What it can do")
        SettingsCard {
            NavigationLink { BotFilesView(bot: currentBot) } label: {
                SettingsRow(title: "Soul, Memory and Skills")
            }
            .buttonStyle(.plain)
            CardDivider()
            NavigationLink { ConnectorsView(bot: bot.profile) } label: {
                SettingsRow(title: "Connectors")
            }
            .buttonStyle(.plain)
            CardDivider()
            Button { showRoutines = true } label: {
                SettingsRow(title: "Routines", value: jobs.count.formatted())
            }
            .buttonStyle(.plain)
            CardDivider()
            Button { showHistory = true } label: {
                SettingsRow(title: "All Conversations")
            }
            .buttonStyle(.plain)
        }
        if !details.toolsets.isEmpty {
            chips(details.toolsets.map { $0.replacingOccurrences(of: "_", with: " ").capitalized })
        }

        if let personality = details.personality, !personality.isEmpty {
            title("Personality")
            VStack(alignment: .leading, spacing: 10) {
                MarkdownText(text: personality).environment(\.fileBot, bot)
                    .lineLimit(showFullPersonality ? nil : 6)
                Button(showFullPersonality ? "Show less" : "Show more") { showFullPersonality.toggle() }
                    .font(.system(size: scaled(13), weight: .semibold))
                    .foregroundStyle(Theme.secondary)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(maxHeight: showFullPersonality ? nil : 220, alignment: .top)
            .clipped()
            .background(Theme.surfaceRaised, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        }
    }

    private func stat(_ value: String, _ label: String) -> some View {
        VStack(spacing: 3) {
            Text(value).font(.system(size: scaled(19), weight: .semibold)).lineLimit(1).minimumScaleFactor(0.7)
            Text(label).font(.system(size: scaled(13))).foregroundStyle(Theme.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    private func title(_ text: String) -> some View {
        Text(text)
            .font(.system(size: scaled(14)))
            .foregroundStyle(Theme.tertiary)
            .padding(.leading, 18)
            .padding(.bottom, -14)
    }

    private func chips(_ labels: [String]) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(labels, id: \.self) { label in
                    Text(label)
                        .font(.system(size: scaled(14), weight: .medium))
                        .padding(.horizontal, 13)
                        .frame(height: scaledHeight(34))
                        .background(Theme.surfaceRaised, in: Capsule())
                }
            }
        }
    }

    private func load() async {
        name = bot.name
        defer { loading = false }
        guard let api else { return }
        do {
            let loaded = try await api.details()
            details = loaded
            name = loaded.title ?? Bot.displayName(for: bot.profile)
            about = loaded.description ?? ""
            jobs = (try? await api.jobs()) ?? []
            growth = try? await api.growth()
            helperJobs = (try? await api.helperJobs().jobs) ?? []
        } catch {
            errorText = AppStore.friendly(error)
        }
    }

    private func save() {
        guard let api else { return }
        saving = true
        errorText = nil
        let newName = name.trimmingCharacters(in: .whitespaces)
        let newAbout = about.trimmingCharacters(in: .whitespacesAndNewlines)
        Task {
            defer { saving = false }
            do {
                try await api.saveProfile(title: newName == currentName ? nil : newName,
                                          description: newAbout == (details?.description ?? "") ? nil : newAbout)
                details = try await api.details()
                await store.syncFromHermes()
                Haptics.success()
            } catch {
                errorText = AppStore.friendly(error)
            }
        }
    }
}

/// Real Hermes faces from the Mac, or the person's own photo.
struct FacePickerView: View {
    let bot: Bot
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var set: FaceSet?
    @State private var photo: PhotosPickerItem?
    @State private var cropping: PickedPhoto?
    @State private var busy = false
    @State private var errorText: String?

    private var api: HermesAPI? { store.api(for: bot.profile) }

    var body: some View {
        ScrollView {
            VStack(spacing: 22) {
                ZStack {
                    Text("Change Face").font(.system(size: scaled(17), weight: .medium))
                    HStack {
                        GlassCircleButton(systemName: "xmark", label: "Close") { dismiss() }
                        Spacer()
                    }
                }
                BotFace(bot: bot, size: 96)
                if let errorText { Text(errorText).font(.system(size: scaled(13))).foregroundStyle(Theme.danger) }
                if let set, set.faces.isEmpty, store.isDemo {
                    // Faces are drawn on the Mac, which a demo doesn't have.
                    DemoNotice()
                } else if let set {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 4), spacing: 16) {
                        ForEach(set.faces) { face in
                            Button { choose(face, seed: set.seed) } label: {
                                faceImage(face).frame(width: 68, height: 68)
                            }
                            .buttonStyle(.plain)
                            .disabled(busy)
                            .accessibilityLabel(face.kind)
                        }
                    }
                } else {
                    ProgressView().frame(height: 200)
                }
                Button {
                    Haptics.tap()
                    Task { await shuffle() }
                } label: {
                    Label("Shuffle faces", systemImage: "dice")
                        .font(.system(size: scaled(16), weight: .medium))
                        .frame(maxWidth: .infinity)
                        .frame(height: 50)
                        .background(Theme.surfaceRaised, in: Capsule())
                }
                .buttonStyle(.plain)
                PhotosPicker(selection: $photo, matching: .images) {
                    Label("Use a photo", systemImage: "photo")
                        .font(.system(size: scaled(16), weight: .medium))
                        .foregroundStyle(Theme.pillText)
                        .frame(maxWidth: .infinity)
                        .frame(height: 50)
                        .background(Theme.pill, in: Capsule())
                }
            }
            .padding(20)
        }
        .foregroundStyle(Theme.primary)
        .background(Theme.surface)
        .presentationCornerRadius(40)
        .task { await shuffle() }
        .onChange(of: photo) { _, item in
            if let item { Task { await load(item) } }
        }
        .sheet(item: $cropping) { picked in
            PhotoCropView(image: picked.image) { data in
                cropping = nil
                run { try await api?.saveAvatar(data) }
            }
        }
    }

    @ViewBuilder
    private func faceImage(_ face: FaceOption) -> some View {
        if let data = Data(base64Encoded: face.png), let image = UIImage(data: data) {
            Image(uiImage: image).resizable().scaledToFit()
        }
    }

    private func shuffle() async {
        do {
            set = try await api?.faces(seed: nil)
        } catch {
            errorText = AppStore.friendly(error)
        }
    }

    private func choose(_ face: FaceOption, seed: String) {
        run { try await api?.saveFace(seed: seed, kind: face.kind) }
    }

    /// A picked photo opens to be fitted before it's saved.
    private func load(_ item: PhotosPickerItem) async {
        photo = nil
        guard let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) else {
            errorText = "That photo couldn't be read."
            return
        }
        cropping = PickedPhoto(image: image)
    }

    private func run(_ work: @escaping () async throws -> Void) {
        busy = true
        errorText = nil
        Task {
            defer { busy = false }
            do {
                try await work()
                await store.syncFromHermes()
                Haptics.success()
                dismiss()
            } catch {
                errorText = AppStore.friendly(error)
            }
        }
    }

}

struct PickedPhoto: Identifiable {
    let id = UUID()
    let image: UIImage
}

/// Fitting a photo to a bot's face: drag and pinch inside a square. The square is what's saved, and both
/// borders sit inside it, so Round shows the circle drawn here and Square the whole square.
struct PhotoCropView: View {
    let image: UIImage
    let done: (Data) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var zoom: CGFloat = 1
    @State private var settledZoom: CGFloat = 1
    @State private var offset: CGSize = .zero
    @State private var settledOffset: CGSize = .zero

    private static let side: CGFloat = 300
    private static let output: CGFloat = 512

    /// Points per image point, at this zoom. At 1 the photo's short side just fills the square.
    private var scale: CGFloat { Self.side / min(image.size.width, image.size.height) * zoom }

    /// Keeps the photo covering the square, so no edge shows.
    private func clamped(_ proposed: CGSize, zoom: CGFloat) -> CGSize {
        let scale = Self.side / min(image.size.width, image.size.height) * zoom
        let spareX = max(0, (image.size.width * scale - Self.side) / 2)
        let spareY = max(0, (image.size.height * scale - Self.side) / 2)
        return CGSize(width: min(spareX, max(-spareX, proposed.width)), height: min(spareY, max(-spareY, proposed.height)))
    }

    var body: some View {
        VStack(spacing: 24) {
            ZStack {
                Text("Fit Photo").font(.system(size: scaled(17), weight: .medium))
                HStack {
                    GlassCircleButton(systemName: "xmark", label: "Cancel") { dismiss() }
                    Spacer()
                }
            }
            Spacer(minLength: 0)
            Image(uiImage: image)
                .resizable()
                .frame(width: image.size.width * scale, height: image.size.height * scale)
                .offset(offset)
                .frame(width: Self.side, height: Self.side)
                .clipShape(RoundedRectangle(cornerRadius: Self.side * 0.26, style: .continuous))
                .overlay {
                    Circle()
                        .strokeBorder(.white.opacity(0.85), style: StrokeStyle(lineWidth: 1.5, dash: [6, 5]))
                        .shadow(color: .black.opacity(0.4), radius: 2)
                }
                .overlay {
                    RoundedRectangle(cornerRadius: Self.side * 0.26, style: .continuous)
                        .strokeBorder(Theme.primary.opacity(0.2), lineWidth: 1)
                }
                .contentShape(Rectangle())
                .gesture(
                    DragGesture()
                        .onChanged { value in
                            offset = clamped(CGSize(width: settledOffset.width + value.translation.width,
                                                    height: settledOffset.height + value.translation.height), zoom: zoom)
                        }
                        .onEnded { _ in settledOffset = offset }
                        .simultaneously(with: MagnifyGesture()
                            .onChanged { value in
                                zoom = min(6, max(1, settledZoom * value.magnification))
                                offset = clamped(offset, zoom: zoom)
                            }
                            .onEnded { _ in
                                settledZoom = zoom
                                settledOffset = offset
                            })
                )
                .accessibilityLabel("Photo")
            Text("Drag and pinch to fit. Round shows the circle, Square the whole tile.")
                .font(.system(size: scaled(13)))
                .foregroundStyle(Theme.secondary)
                .multilineTextAlignment(.center)
            Slider(value: Binding(get: { zoom }, set: { new in
                zoom = new
                settledZoom = new
                offset = clamped(offset, zoom: new)
                settledOffset = offset
            }), in: 1...6)
                .accessibilityLabel("Zoom")
                .frame(maxWidth: Self.side)
            Spacer(minLength: 0)
            Button {
                Haptics.tap()
                if let data = Self.render(image, zoom: zoom, offset: offset) { done(data) }
            } label: {
                Text("Use Photo")
                    .font(.system(size: scaled(16), weight: .medium))
                    .foregroundStyle(Theme.pillText)
                    .frame(maxWidth: .infinity)
                    .frame(height: 50)
                    .background(Theme.pill, in: Capsule())
            }
            .buttonStyle(.plain)
        }
        .padding(20)
        .foregroundStyle(Theme.primary)
        .background(Theme.surface)
        .presentationCornerRadius(40)
    }

    /// The square as shown, as a 512 pixel PNG, well inside Hermes's 2 MB limit.
    static func render(_ image: UIImage, zoom: CGFloat, offset: CGSize) -> Data? {
        let scale = side / min(image.size.width, image.size.height) * zoom
        // Where the square's corner falls on the photo, in the photo's own points.
        let cropX = (image.size.width * scale / 2 - side / 2 - offset.width) / scale
        let cropY = (image.size.height * scale / 2 - side / 2 - offset.height) / scale
        let k = output * scale / side
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: CGSize(width: output, height: output), format: format).pngData { _ in
            image.draw(in: CGRect(x: -cropX * k, y: -cropY * k, width: image.size.width * k, height: image.size.height * k))
        }
    }
}

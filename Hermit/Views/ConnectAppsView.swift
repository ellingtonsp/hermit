import SwiftUI

struct ConnectAppsView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var toolsets: [Toolset] = []
    @State private var skills: [BotFile] = []
    @State private var skillsNote: String?
    @State private var filter = "All"
    @State private var search = ""
    @State private var loading = true
    @State private var bot: Bot?
    @State private var creating = false

    private let filters = ["All", "Tools", "Skills"]
    /// One row per profile: the main bots, whose tools and skills these are.
    private var bots: [Bot] { store.bots.filter(\.usesBotChat) }

    private func matches(_ name: String, _ detail: String?) -> Bool {
        search.isEmpty || name.localizedCaseInsensitiveContains(search)
            || (detail?.localizedCaseInsensitiveContains(search) ?? false)
    }

    private var visibleToolsets: [Toolset] {
        filter == "Skills" ? [] : toolsets.filter { matches($0.label ?? $0.name, $0.description) }
    }

    private var visibleSkills: [BotFile] {
        filter == "Tools" ? [] : skills.filter { matches($0.title, $0.subtitle) }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                GlassCircleButton(systemName: "chevron.left", label: "Back") { dismiss() }
                Text("Tools and Skills").font(.system(size: scaled(19)))
                Spacer()
                if bot != nil {
                    GlassCircleButton(systemName: "plus", label: "New skill") { creating = true }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)

            HStack(spacing: 8) {
                if bots.count > 1 {
                    Menu {
                        ForEach(bots) { candidate in
                            Button(candidate.name) {
                                bot = candidate
                                Task { await load() }
                            }
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Text(bot?.name ?? "Choose a bot").lineLimit(1)
                            Image(systemName: "chevron.up.chevron.down").font(.system(size: scaled(11), weight: .semibold))
                        }
                        .font(.system(size: scaled(15), weight: .medium))
                        .foregroundStyle(Theme.primary)
                        .padding(.horizontal, 15)
                        .frame(height: scaledHeight(36))
                        .background(Theme.surfaceRaised, in: Capsule())
                    }
                    .accessibilityLabel("Bot: \(bot?.name ?? "none")")
                }
                ForEach(filters, id: \.self) { name in
                    Button { filter = name } label: {
                        Text(name)
                            .font(.system(size: scaled(15), weight: .medium))
                            .foregroundStyle(filter == name ? Theme.pillText : Theme.primary)
                            .padding(.horizontal, 15)
                            .frame(height: scaledHeight(36))
                            .background(filter == name ? Theme.pill : Theme.surfaceRaised, in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 8)

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 18) {
                    if loading { ProgressView().frame(maxWidth: .infinity).padding(.top, 40) }
                    if !visibleSkills.isEmpty {
                        sectionTitle("Skills", "What \(bot?.name ?? "this bot") has learned to do. Tap one to read or change it.")
                        ForEach(visibleSkills) { skill in
                            if let bot {
                                NavigationLink { BotFileView(bot: bot, file: skill).environment(store) } label: {
                                    AppRow(icon: "sparkles", title: skill.title, detail: skill.subtitle, status: nil, opens: true)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    } else if !loading, filter != "Tools", let skillsNote {
                        sectionTitle("Skills", nil)
                        Text(skillsNote).font(.system(size: scaled(13))).foregroundStyle(Theme.secondary)
                    }
                    if !visibleToolsets.isEmpty {
                        sectionTitle("Tools", "What Hermes lets this bot use. To change it, run hermes -p \(bot?.profile ?? "default") tools on your \(Host.name).")
                        ForEach(visibleToolsets) { set in
                            AppRow(icon: "puzzlepiece.extension", title: set.label ?? set.name, detail: set.description,
                                   status: set.enabled ? "On" : (set.configured ? "Off" : "Not set up"), opens: false)
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 6)
            }
        }
        .foregroundStyle(Theme.primary)
        .background(Theme.background)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass")
                TextField("Search tools and skills", text: $search).autocorrectionDisabled()
            }
            .padding(.horizontal, 16)
            .frame(height: 50)
            .glass(Capsule())
            .padding(.horizontal, 24)
            .padding(.bottom, 6)
        }
        .toolbar(.hidden, for: .navigationBar)
        .task {
            if bot == nil { bot = bots.first }
            await load()
        }
        .sheet(isPresented: $creating) {
            if let bot { NewSkillSheet(bot: bot) { await load() }.environment(store) }
        }
    }

    private func sectionTitle(_ text: String, _ detail: String?) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(text).font(.system(size: scaled(19)))
            if let detail { Text(detail).font(.system(size: scaled(13))).foregroundStyle(Theme.secondary) }
        }
    }

    private func load() async {
        defer { loading = false }
        guard let bot, let api = store.api(for: bot.profile) else { return }
        toolsets = (try? await api.toolsets()) ?? []
        do {
            skills = try await api.botFiles().filter { $0.group == "skill" }
            skillsNote = skills.isEmpty ? "\(bot.name) has no skills yet. Tap + to write one, or ask it to learn something." : nil
        } catch {
            skills = []
            skillsNote = AppStore.friendly(error)
        }
    }
}

/// The text of a new skill file, kept apart from the form so it can be checked on its own.
enum SkillWriter {
    /// The version of a file that doesn't exist yet, which tells the Mac this is a new one.
    static let emptyVersion = "e3b0c44298fc1c14"

    /// A folder name Hermes accepts: lowercase words joined by dashes.
    static func slug(_ name: String) -> String {
        let words = name.lowercased().split { !($0.isASCII && ($0.isLetter || $0.isNumber)) }
        return String(words.joined(separator: "-").prefix(48))
    }

    static func document(name: String, summary: String, steps: String) -> String {
        let line = summary.replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespaces)
        return "---\nname: \(slug(name))\ndescription: \(line)\n---\n\n# \(name.trimmingCharacters(in: .whitespaces))\n\n\(steps.trimmingCharacters(in: .whitespacesAndNewlines))\n"
    }
}

/// Writes a new skill into a bot's own folder.
private struct NewSkillSheet: View {
    let bot: Bot
    let saved: () async -> Void
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var summary = ""
    @State private var steps = ""
    @State private var saving = false
    @State private var errorText: String?

    private var ready: Bool {
        SkillWriter.slug(name).count >= 2 && ![summary, steps].contains { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Weekly digest", text: $name)
                } header: {
                    Text("Name")
                } footer: {
                    Text("For \(bot.name) only.")
                }
                Section {
                    TextField("When to use it, in a sentence", text: $summary, axis: .vertical).lineLimit(1...3)
                } header: {
                    Text("What it's for")
                } footer: {
                    Text("The bot reads this to decide when the skill applies.")
                }
                Section("How to do it") {
                    TextField("The steps, in your own words", text: $steps, axis: .vertical).lineLimit(6...16)
                }
                if let errorText { Section { Text(errorText).foregroundStyle(Theme.danger) } }
            }
            .navigationTitle("New Skill")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(saving ? "Saving" : "Save") { save() }.disabled(!ready || saving)
                }
            }
        }
    }

    private func save() {
        guard let api = store.api(for: bot.profile) else { return }
        saving = true
        errorText = nil
        let path = "skills/\(SkillWriter.slug(name))/SKILL.md"
        let content = SkillWriter.document(name: name, summary: summary, steps: steps)
        Task {
            defer { saving = false }
            do {
                _ = try await api.saveBotFile(path, content: content, version: SkillWriter.emptyVersion)
                Haptics.success()
                await saved()
                dismiss()
            } catch let error as APIError where error.status == 404 {
                errorText = "A skill with that name already exists, or the Hermit plugin on your \(Host.name) needs updating. Try another name first."
            } catch {
                errorText = AppStore.friendly(error)
            }
        }
    }
}

private struct AppRow: View {
    let icon: String
    let title: String
    let detail: String?
    let status: String?
    /// A row that leads somewhere gets a chevron. One that doesn't shows its state as plain words.
    var opens = false

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: icon)
                .font(.system(size: scaled(21)))
                .frame(width: 46, height: 46)
                .background(Theme.surfaceRaised, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: scaled(18))).lineLimit(1)
                if let detail, !detail.isEmpty {
                    Text(detail).font(.system(size: scaled(14))).foregroundStyle(Theme.secondary).lineLimit(2)
                }
            }
            Spacer(minLength: 8)
            if let status {
                Text(status).font(.system(size: scaled(14))).foregroundStyle(status == "On" ? Theme.secondary : Theme.tertiary)
            }
            if opens {
                Image(systemName: "chevron.right").font(.system(size: scaled(13), weight: .semibold)).foregroundStyle(Theme.tertiary)
            }
        }
        .contentShape(Rectangle())
    }
}

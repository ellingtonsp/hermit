import SwiftUI

struct BotFile: Decodable, Identifiable, Hashable, Sendable {
    let path: String
    let title: String
    let group: String
    var subtitle: String?
    var chars: Int?
    var limit: Int?
    var id: String { path }

    func matches(_ search: String) -> Bool {
        let term = search.trimmingCharacters(in: .whitespaces)
        return term.isEmpty || title.localizedCaseInsensitiveContains(term)
            || (subtitle ?? "").localizedCaseInsensitiveContains(term)
    }
}

struct BotFileList: Decodable, Sendable { let files: [BotFile] }

struct BotFileContent: Decodable, Sendable {
    let path: String
    var content: String
    var version: String
    var limit: Int?
    var sharedWith: [String]
}

struct BotFileSaved: Decodable, Sendable { let version: String }

/// A bot's soul, memory and skills.
struct BotFilesView: View {
    static let noServer = "Pair your own Hermes to see this."

    let bot: Bot
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var files: [BotFile]?
    @State private var errorText: String?
    @State private var search = ""

    private var skills: [BotFile] { (files ?? []).filter { $0.group == "skill" && $0.matches(search) } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 14) {
                    GlassCircleButton(systemName: "chevron.left", label: "Back") { dismiss() }
                    Text("Soul, Memory and Skills").font(.system(size: scaled(19)))
                }
                if let files {
                    card(files.filter { $0.group != "skill" })
                    Text("Skills").font(.system(size: scaled(14), weight: .medium)).foregroundStyle(Theme.secondary).padding(.horizontal, 4)
                    TextField("Search skills", text: $search)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .padding(.horizontal, 18)
                        .padding(.vertical, 12)
                        .background(Theme.surfaceRaised, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    if skills.isEmpty {
                        Text("No skills found").foregroundStyle(Theme.tertiary).padding(.horizontal, 4)
                    } else {
                        card(skills)
                    }
                } else if let errorText {
                    Text(errorText).foregroundStyle(Theme.danger)
                } else {
                    ProgressView().frame(maxWidth: .infinity).padding(.top, 40)
                }
            }
            .padding(16)
        }
        .foregroundStyle(Theme.primary)
        .background(Theme.surface)
        .toolbar(.hidden, for: .navigationBar)
        .task {
            guard let api = store.api(for: bot.profile) else { errorText = Self.noServer; return }
            do { files = try await api.botFiles() }
            catch { errorText = AppStore.friendly(error) }
        }
    }

    private func card(_ rows: [BotFile]) -> some View {
        SettingsCard {
            ForEach(Array(rows.enumerated()), id: \.element.id) { index, file in
                NavigationLink { BotFileView(bot: bot, file: file) } label: {
                    SettingsRow(title: file.title, subtitle: subtitle(file))
                }
                .buttonStyle(.plain)
                if index < rows.count - 1 { CardDivider() }
            }
        }
    }

    private func subtitle(_ file: BotFile) -> String? {
        if let limit = file.limit, let chars = file.chars { return "\(chars.formatted()) of \(limit.formatted()) characters" }
        return (file.subtitle?.isEmpty ?? true) ? nil : file.subtitle
    }
}

/// Reads one file. Editing happens in a sheet, so a swipe back can't throw away unsaved work.
struct BotFileView: View {
    let bot: Bot
    let file: BotFile
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var loaded: BotFileContent?
    @State private var errorText: String?
    @State private var editing = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 14) {
                    GlassCircleButton(systemName: "chevron.left", label: "Back") { dismiss() }
                    Text(file.title).font(.system(size: scaled(19))).lineLimit(1)
                    Spacer()
                    if loaded != nil {
                        Button("Edit") { editing = true }.font(.system(size: scaled(17), weight: .semibold))
                    }
                }
                if let loaded {
                    if !loaded.sharedWith.isEmpty { SharedSkillNote(names: loaded.sharedWith) }
                    reading(BotFileReading(path: file.path, content: loaded.content))
                } else if let errorText {
                    Text(errorText).foregroundStyle(Theme.danger)
                } else {
                    ProgressView().frame(maxWidth: .infinity).padding(.top, 40)
                }
            }
            .padding(16)
        }
        .foregroundStyle(Theme.primary)
        .background(Theme.surface)
        .toolbar(.hidden, for: .navigationBar)
        .task { await load() }
        .sheet(isPresented: $editing) {
            if let loaded {
                BotFileEditor(bot: bot, file: file, loaded: loaded) { self.loaded = $0 }.environment(store)
            }
        }
    }

    @ViewBuilder
    private func reading(_ page: BotFileReading) -> some View {
        if let description = page.description {
            Text(description).font(.system(size: scaled(15))).foregroundStyle(Theme.secondary)
        }
        if page.sections.isEmpty {
            Text("Nothing here yet").foregroundStyle(Theme.tertiary)
        } else if page.sections.count == 1 {
            MarkdownText(text: page.sections[0]).environment(\.fileBot, bot).frame(maxWidth: .infinity, alignment: .leading)
        } else {
            SettingsCard {
                ForEach(Array(page.sections.enumerated()), id: \.offset) { index, section in
                    MarkdownText(text: section).environment(\.fileBot, bot)
                        .padding(.horizontal, 18)
                        .padding(.vertical, 12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if index < page.sections.count - 1 { CardDivider() }
                }
            }
        }
    }

    private func load() async {
        guard let api = store.api(for: bot.profile) else { errorText = BotFilesView.noServer; return }
        do { loaded = try await api.botFile(file.path) }
        catch { errorText = AppStore.friendly(error) }
    }
}

private struct SharedSkillNote: View {
    let names: [String]

    var body: some View {
        Text("Also used by \(names.formatted()). Saving changes it for them too.")
            .font(.system(size: scaled(13)))
            .foregroundStyle(Theme.secondary)
    }
}

private struct BotFileEditor: View {
    let bot: Bot
    let file: BotFile
    let loaded: BotFileContent
    let onSaved: (BotFileContent) -> Void
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var draft = ""
    @State private var version = ""
    @State private var saving = false
    @State private var errorText: String?
    @State private var confirmDiscard = false
    @State private var conflict = false

    private var changed: Bool { draft != loaded.content }
    private var overLimit: Bool { loaded.limit.map { draft.count > $0 } ?? false }

    private var hint: String {
        let timing = "\(bot.name) picks this up in its next conversation."
        return file.group == "memory" ? "The − button starts a new memory entry. \(timing)" : timing
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Button("Cancel") { if changed { confirmDiscard = true } else { dismiss() } }
                    .confirmationDialog("Discard your changes?", isPresented: $confirmDiscard, titleVisibility: .visible) {
                        Button("Discard", role: .destructive) { dismiss() }
                    }
                Spacer()
                Text(file.title).font(.system(size: scaled(17), weight: .semibold)).lineLimit(1)
                Spacer()
                if saving {
                    ProgressView()
                } else {
                    Button("Save") { Task { await save(version) } }
                        .font(.system(size: scaled(17), weight: .semibold))
                        .disabled(!changed)
                }
            }
            if !loaded.sharedWith.isEmpty { SharedSkillNote(names: loaded.sharedWith) }
            MarkdownEditor(text: $draft, offersEntryDivider: file.group == "memory")
            if let errorText { Text(errorText).font(.system(size: scaled(13))).foregroundStyle(Theme.danger) }
            HStack(alignment: .top) {
                Text(hint).font(.system(size: scaled(13))).foregroundStyle(Theme.secondary)
                Spacer(minLength: 10)
                if let limit = loaded.limit {
                    Text("\(draft.count.formatted()) of \(limit.formatted())")
                        .font(.system(size: scaled(13)))
                        .foregroundStyle(overLimit ? Theme.danger : Theme.tertiary)
                }
            }
        }
        .padding(16)
        .foregroundStyle(Theme.primary)
        .background(Theme.surface)
        .interactiveDismissDisabled(changed)
        .onAppear {
            draft = loaded.content
            version = loaded.version
        }
        .alert("This changed while you were editing", isPresented: $conflict) {
            Button("Replace with Mine", role: .destructive) { Task { await replaceLatest() } }
            Button("Keep Editing", role: .cancel) {}
        } message: {
            Text("\(bot.name) may have updated it. Replacing removes that change.")
        }
    }

    private func save(_ base: String) async {
        guard let api = store.api(for: bot.profile) else { return }
        saving = true
        defer { saving = false }
        errorText = nil
        do {
            let saved = try await api.saveBotFile(file.path, content: draft, version: base)
            var updated = loaded
            updated.content = draft
            updated.version = saved
            onSaved(updated)
            Haptics.step()
            dismiss()
        } catch let error as APIError where error.status == 409 {
            conflict = true
        } catch {
            errorText = AppStore.friendly(error)
        }
    }

    private func replaceLatest() async {
        do {
            guard let latest = try await store.api(for: bot.profile)?.botFile(file.path) else { return }
            await save(latest.version)
        } catch {
            errorText = AppStore.friendly(error)
        }
    }
}

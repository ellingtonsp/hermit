import SwiftUI

/// Chooses a model for one bot, or the default for all of them.
struct ModelPickerView: View {
    enum Scope {
        case bot(String)
        case global
        /// One chat only, until it starts over. The bot's own model is left alone.
        case chat(profile: String, session: String)
    }

    let scope: Scope
    let current: String?
    let onChange: () -> Void
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var providers: [ModelProvider] = []
    @State private var configured: Set<ConfiguredModel> = []
    @State private var showAll = false
    @State private var search = ""
    @State private var applyToAll = false
    @State private var saving: String?
    @State private var errorText: String?
    @State private var pendingChoice: (model: String, provider: String, message: String, token: String?)?
    @State private var loaded = false
    @State private var waiting = false
    /// What Hermes says this bot uses now, which is more exact than the name passed in.
    @State private var active: (model: String?, provider: String?) = (nil, nil)

    private var profile: String {
        switch scope {
        case .bot(let profile): profile
        case .global: "default"
        case .chat(let profile, _): profile
        }
    }

    private var title: String {
        switch scope {
        case .bot: "Model"
        case .global: "Default Model"
        case .chat: "Model for This Chat"
        }
    }

    /// The same model name can be sold by two providers, so the tick needs both to match when both are known.
    private func isCurrent(_ model: String, in provider: ModelProvider) -> Bool {
        guard model == (active.model ?? current) else { return false }
        guard let chosen = active.provider, !chosen.isEmpty else { return true }
        return provider.slug == chosen || provider.slug.replacingOccurrences(of: "custom:", with: "") == chosen
    }

    private var visibleCount: Int { providers.reduce(0) { $0 + models($1).count } }

    private var isGlobal: Bool {
        if case .global = scope { return true }
        return false
    }

    private var api: HermesAPI? { store.api(for: profile) }

    private func isConfigured(_ model: String, in provider: ModelProvider) -> Bool {
        let slug = provider.slug.replacingOccurrences(of: "custom:", with: "")
        return configured.contains { $0.model == model && $0.provider == slug }
    }

    /// Speech, embedding and image models can't run a bot.
    private func isChatModel(_ model: String) -> Bool {
        let name = model.lowercased()
        return !["embed", "kokoro", "whisper", "tts", "stt", "rerank", "image", "dall-e", "moderation"]
            .contains { name.contains($0) }
    }

    private func models(_ provider: ModelProvider) -> [String] {
        (provider.models ?? []).filter { model in
            isChatModel(model) && (showAll || isConfigured(model, in: provider) || isCurrent(model, in: provider))
                && (search.isEmpty || model.localizedCaseInsensitiveContains(search))
        }
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 14) {
                    GlassCircleButton(systemName: "chevron.left", label: "Back") { dismiss() }
                    Text(title).font(.system(size: scaled(19)))
                }
                if isGlobal {
                    SettingsCard {
                        ToggleRow(title: "Apply to all bots", subtitle: "Otherwise only \(Bot.displayName(for: "default")) changes", isOn: $applyToAll)
                    }
                }
                if let errorText { Text(errorText).font(.system(size: scaled(13))).foregroundStyle(Theme.danger) }
                if case .chat = scope {
                    Text("Only this chat changes, until it starts over. The bot keeps its own model everywhere else.")
                        .font(.system(size: scaled(13))).foregroundStyle(Theme.secondary).padding(.horizontal, 4)
                }
                if !loaded && errorText == nil {
                    VStack(spacing: 10) {
                        ProgressView()
                        if waiting { Text("Waiting for Hermes. It can take half a minute after a restart.").font(.system(size: scaled(13))).foregroundStyle(Theme.secondary) }
                    }
                    .frame(maxWidth: .infinity).padding(.top, 40)
                }
                if loaded && providers.isEmpty {
                    emptyNote("No model providers are signed in on your \(Host.name).", "Run `hermes model` in a terminal there to add one, then come back.")
                } else if loaded && visibleCount == 0 {
                    emptyNote(search.isEmpty ? "No models are set up yet." : "No models match \"\(search)\".",
                              showAll ? "Check the spelling, or clear the search." : "Tap \"Show more from your providers\" to see everything they offer.")
                }
                ForEach(providers) { provider in
                    let list = models(provider)
                    if !list.isEmpty {
                        Text(provider.name)
                            .font(.system(size: scaled(14)))
                            .foregroundStyle(Theme.tertiary)
                            .padding(.leading, 18)
                            .padding(.bottom, -8)
                        SettingsCard {
                            ForEach(list, id: \.self) { model in
                                Button { choose(model, provider: provider.slug, confirm: false) } label: {
                                    HStack {
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(model).font(.system(size: scaled(17))).lineLimit(1)
                                            // Two providers can sell the same model under nearly the same name.
                                            Text("through \(provider.name)").font(.system(size: scaled(13))).foregroundStyle(Theme.secondary)
                                        }
                                        Spacer()
                                        if saving == model {
                                            ProgressView()
                                        } else if isCurrent(model, in: provider) {
                                            Image(systemName: "checkmark").font(.system(size: scaled(15), weight: .semibold))
                                        }
                                    }
                                    .padding(.horizontal, 18)
                                    .padding(.vertical, 12)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .disabled(saving != nil)
                                if model != list.last { CardDivider() }
                            }
                        }
                    }
                }
                if !providers.isEmpty {
                    Button(showAll ? "Show configured models only" : "Show more from your providers") {
                        Haptics.step()
                        showAll.toggle()
                    }
                    .font(.system(size: scaled(13), weight: .semibold))
                    .foregroundStyle(Theme.secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 6)
                }
            }
            .padding(16)
        }
        .foregroundStyle(Theme.primary)
        .background(Theme.surface)
        .toolbar(.hidden, for: .navigationBar)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass")
                TextField("Search models", text: $search).autocorrectionDisabled()
            }
            .padding(.horizontal, 16)
            .frame(height: 50)
            .glass(Capsule())
            .padding(.horizontal, 24)
            .padding(.bottom, 6)
        }
        .alert("Use this model?", isPresented: Binding(get: { pendingChoice != nil }, set: { if !$0 { pendingChoice = nil } })) {
            Button("Cancel", role: .cancel) {}
            Button("Use Model") {
                if let choice = pendingChoice { choose(choice.model, provider: choice.provider, confirm: true, token: choice.token) }
            }
        } message: {
            Text(pendingChoice?.message ?? "")
        }
        .task { await load() }
    }

    private func emptyNote(_ headline: String, _ detail: String) -> some View {
        VStack(spacing: 6) {
            Text(headline).font(.system(size: scaled(16), weight: .medium))
            Text(.init(detail)).font(.system(size: scaled(13))).foregroundStyle(Theme.secondary).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 30)
        .padding(.horizontal, 20)
    }

    /// Hermes takes about 20 seconds to come back after a restart, so a failure here is usually brief.
    private func load() async {
        guard api != nil else {
            errorText = "This bot isn't connected."
            return
        }
        for attempt in 1...8 {
            do {
                configured = Set(try await api?.configuredModels() ?? [])
                let options = try await api?.modelOptions()
                providers = (options?.providers ?? []).filter { $0.authenticated == true }
                // A chat's own pick isn't in the bot's settings, so the name passed in is all there is to go on.
                if case .chat = scope {} else { active = (options?.model, options?.provider) }
                errorText = nil
                loaded = true
                return
            } catch {
                if Task.isCancelled { return }
                // A wrong key or a missing route won't fix itself, so only a Hermes that's down is waited for.
                let status = (error as? APIError)?.status ?? 0
                if attempt == 8 || [401, 403, 404].contains(status) {
                    errorText = AppStore.friendly(error)
                    return
                }
                waiting = true
                try? await Task.sleep(for: .seconds(4))
            }
        }
    }

    private func choose(_ model: String, provider: String, confirm: Bool, token: String? = nil) {
        guard let api else {
            errorText = isGlobal ? "The default model is \(Bot.displayName(for: "default"))'s. Connect that bot to change it."
                : "This bot isn't connected."
            return
        }
        saving = model
        errorText = nil
        Task {
            defer { saving = nil }
            do {
                if case .chat(_, let session) = scope {
                    var fields: [String: any Sendable] = ["model": model, "provider": provider.replacingOccurrences(of: "custom:", with: "")]
                    if let token { fields["confirm"] = token }
                    let edit: SessionEdit = try await api.sessionControl("model", session: session, fields: fields)
                    if edit.confirm_required == true {
                        pendingChoice = (model, provider, edit.confirm_message ?? "This model may cost more. Use it for this chat?", edit.confirm)
                        return
                    }
                } else {
                    let result = isGlobal
                        ? try await api.setDefaultModel(model, provider: provider, confirm: confirm, all: applyToAll)
                        : try await api.setModel(model, provider: provider, confirm: confirm)
                    if let message = result.confirm {
                        pendingChoice = (model, provider, message, nil)
                        return
                    }
                    if let failed = result.failed, !failed.isEmpty {
                        // The default did change. Say which bots didn't follow, by the names people know.
                        active = (model, provider)
                        onChange()
                        errorText = "Changed the default, but not for: " + failed.map { Bot.displayName(for: $0) }.joined(separator: ", ") + "."
                        return
                    }
                }
                Haptics.success()
                onChange()
                dismiss()
            } catch {
                errorText = AppStore.friendly(error)
            }
        }
    }
}

import SwiftUI

/// A mini app's own server: what the bot wants the Mac to run, the secrets it would be given, and the
/// owner's say. Shown before a server runs for the first time, and from the mini app's menu after that.
struct MiniAppServerPanel: View {
    let app: MiniApp
    let bot: Bot
    let server: MiniAppServer?
    let changed: (MiniAppServer) -> Void
    @Environment(AppStore.self) private var store
    @State private var loaded: MiniAppServer?
    @State private var errorText: String?
    @State private var working = false
    @State private var adding: MiniAppServer.Secret?
    @State private var value = ""
    @State private var changedNote: String?

    private var detail: MiniAppServer? { loaded ?? server }

    var body: some View {
        Form {
            if let detail {
                Section {
                    LabeledContent("Status", value: Self.status(detail))
                    if let changedNote {
                        Text(changedNote).font(.system(size: scaled(14))).foregroundStyle(Theme.danger)
                    }
                    if let problem = detail.problem {
                        Text(problem).font(.system(size: scaled(14))).foregroundStyle(Theme.danger)
                    }
                    if let command = detail.command {
                        // All of it, however long: this is what the OK is for.
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Runs").font(.system(size: scaled(13))).foregroundStyle(Theme.secondary)
                            Text(command).font(.system(size: scaled(14), design: .monospaced)).textSelection(.enabled)
                        }
                    }
                } footer: {
                    Text(detail.needsOK
                         ? "\(bot.name) wrote a small program for \(app.title). Your \(Host.name) will run it and keep it running, so the page can show live data and do things. \(Self.reach(detail.sandboxed)) You're asked again if its command, secrets or code change."
                         : "Your \(Host.name) runs this for \(app.title) and restarts it if it stops.")
                }
                if let secrets = detail.secrets, !secrets.isEmpty {
                    Section {
                        ForEach(secrets) { secret in
                            HStack {
                                Text(secret.name).font(.system(size: scaled(15), design: .monospaced)).lineLimit(1)
                                Spacer()
                                if !secret.allowed {
                                    Text("Not allowed").font(.system(size: scaled(14))).foregroundStyle(Theme.danger)
                                } else if secret.have {
                                    Image(systemName: "checkmark.circle.fill").foregroundStyle(.green).accessibilityLabel("Saved")
                                } else {
                                    Button("Add") { value = ""; adding = secret }.font(.system(size: scaled(15), weight: .medium))
                                }
                            }
                        }
                    } header: {
                        Text("Secrets It's Given")
                    } footer: {
                        Text("These come from Hermes on your \(Host.name): your secrets manager if you use one, or \(bot.name)'s private settings. One you add here is saved on your \(Host.name) in those settings, and is never shown again or sent back to this phone.")
                    }
                }
                Section {
                    if detail.needsOK {
                        Button("Allow and Start") { act { try await $0.allowMiniAppServer(app.name, true, mark: detail.mark) } }
                            .font(.system(size: scaled(17), weight: .semibold))
                    } else {
                        Button("Stop and Turn Off", role: .destructive) { act { try await $0.allowMiniAppServer(app.name, false) } }
                    }
                }
                .disabled(working)
                if let log = detail.log, !log.isEmpty {
                    Section("What It Last Said") {
                        Text(log).font(.system(size: scaled(12), design: .monospaced)).foregroundStyle(Theme.secondary).textSelection(.enabled)
                    }
                }
            } else if let errorText {
                Section { Text(errorText).foregroundStyle(Theme.secondary) }
            } else {
                Section { ProgressView().frame(maxWidth: .infinity) }
            }
        }
        .task { await load() }
        .alert("Add \(adding?.name ?? "Secret")", isPresented: Binding(get: { adding != nil }, set: { if !$0 { adding = nil } })) {
            SecureField("Value", text: $value)
            Button("Save") {
                guard let secret = adding else { return }
                let typed = value
                value = ""
                act { try await $0.addMiniAppSecret(app.name, name: secret.name, value: typed) }
            }
            Button("Cancel", role: .cancel) { value = "" }
        } message: {
            Text("Saved on your \(Host.name) for \(bot.name). If you keep Hermes's secrets in a manager such as 1Password, add it there instead.")
        }
    }

    /// What the program can get at, as the computer there will really run it. One that doesn't say may not fence it in.
    nonisolated static func reach(_ sandboxed: Bool?, host: String = Host.name) -> String {
        switch sandboxed {
        case true?: "It can use the internet and the secrets listed here. macOS keeps it out of your home folder, where your files and other bots' keys are, but not out of everything: it can read external drives, for one."
        case false?: "It can use the internet and the secrets listed here, and nothing on your \(host) keeps it from your files or other bots' keys. Allow it only if you trust this bot with all of that."
        case nil: "It can use the internet and the secrets listed here, and it may be able to read your files and other bots' keys. Update Hermit on your \(host) to see whether it can."
        }
    }

    nonisolated static func status(_ server: MiniAppServer) -> String {
        switch server.state {
        case "needs_ok": "Waiting for your OK"
        case "running": "Running"
        case "stopped": "Not running"
        default: "Can't run"
        }
    }

    private func act(_ work: @escaping (HermesAPI) async throws -> MiniAppServer) {
        guard let api = store.api(for: bot.profile) else { return }
        working = true
        errorText = nil
        Haptics.tap()
        Task {
            do {
                let now = try await work(api)
                loaded = now
                changed(now)
            } catch let error as APIError where error.status == 409 {
                // It changed while this screen was open, so what's shown is loaded again before any OK.
                changedNote = error.message
                await load()
            } catch {
                errorText = AppStore.friendly(error)
            }
            working = false
        }
    }

    private func load() async {
        guard let api = store.api(for: bot.profile) else {
            errorText = "\(bot.name) isn't connected."
            return
        }
        do {
            loaded = try await api.miniAppServer(app.name)
        } catch {
            if detail == nil { errorText = AppStore.friendly(error) }
        }
    }
}

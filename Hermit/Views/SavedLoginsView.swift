import SwiftUI

/// The logins saved for a page in the password manager Hermes uses, to pick by name. A tap has the computer
/// fill it: the password goes from the manager into the page there, and never to this device, the chat or a
/// bot. When nothing fits, a line says why. Shows nothing while Saved logins is off.
struct SavedLoginRows: View {
    let site: String
    var tab: String?
    var profile: String?
    /// The page wants a one-time code, so a tap enters the login's code and not its password.
    var code = false
    var decision: String?
    var session: String?
    /// Called once a login or code is in the page, with what to tell the owner.
    let onFilled: (String) -> Void
    @Environment(AppStore.self) private var store
    @AppStorage(Integrations.browserLogins) private var on = true
    @State private var found: SavedLogins?
    @State private var filling: String?
    @State private var errorText: String?

    var body: some View {
        if on {
            VStack(alignment: .leading, spacing: 8) {
                if let found {
                    ForEach(found.logins) { login in row(login) }
                    if let note = found.note, found.logins.isEmpty {
                        Label(note, systemImage: "key.slash")
                            .font(.system(size: scaled(13))).foregroundStyle(Theme.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                if let errorText {
                    Text(errorText).font(.system(size: scaled(13))).foregroundStyle(Theme.danger)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .task { await load() }
        }
    }

    private func row(_ login: SavedLogin) -> some View {
        HStack(spacing: 8) {
            Button {
                Task { await fill(login, code: code) }
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: code ? "number" : "key.fill").foregroundStyle(Theme.secondary)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(code ? "Code for \(login.label)" : login.label)
                            .font(.system(size: scaled(16), weight: .medium)).lineLimit(1)
                        if !login.detail.isEmpty {
                            Text(login.detail).font(.system(size: scaled(13))).foregroundStyle(Theme.secondary).lineLimit(1)
                        }
                    }
                    Spacer(minLength: 0)
                    if filling == login.id { ProgressView() }
                }
                .padding(.horizontal, 14).padding(.vertical, 10)
                .background(Theme.fill, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(code ? "Enter the code for \(login.label)" : "Sign in with \(login.label)")
            if !code {
                // The page that comes after a password often asks for the login's one-time code.
                Button {
                    Task { await fill(login, code: true) }
                } label: {
                    Image(systemName: "number")
                        .frame(width: 44, height: 44)
                        .background(Theme.fill, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Enter the one-time code for \(login.label)")
            }
        }
        .disabled(filling != nil)
    }

    private func load() async {
        guard found == nil, let api = store.bridgeAPI else { return }
        // A bridge too old to know saved logins, or one with them off, just leaves the rows out.
        found = try? await api.savedLogins(tab: tab, site: site, profile: profile)
    }

    private func fill(_ login: SavedLogin, code: Bool) async {
        guard filling == nil, let api = store.bridgeAPI else { return }
        filling = login.id
        errorText = nil
        defer { filling = nil }
        do {
            try await api.fillSavedLogin(login, site: site, tab: tab, profile: profile, code: code,
                                         decision: decision, session: session)
            onFilled(code ? "Entered the code for \(login.label)" : "Signed in with \(login.label)")
        } catch {
            errorText = AppStore.friendly(error)
        }
    }
}

/// Settings' check of the password manager: which bots have one, and what each can see in it.
struct VaultStatusView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var bots: [VaultBot]?
    @State private var errorText: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                GlassCircleButton(systemName: "chevron.left", label: "Back") { dismiss() }
                SettingsCard {
                    if let bots {
                        ForEach(Array(bots.enumerated()), id: \.element.id) { index, bot in
                            if index > 0 { CardDivider() }
                            SettingsRow(title: store.bots.first { $0.profile == bot.profile }?.name ?? bot.profile,
                                        subtitle: bot.summary, showsChevron: false)
                        }
                    } else {
                        SettingsRow(title: errorText ?? "Checking each bot", subtitle: nil, showsChevron: false)
                    }
                }
                Text("Bots and this page read the password manager Hermes is set up with on the \(Host.name), such as 1Password with a service account. What a bot can see is decided there: put a login in a vault the bots were given, with the site's address on it, and its one-time code if a bot should pass that step alone. A login fills only on its own site.")
                    .font(.system(size: scaled(13))).foregroundStyle(Theme.secondary)
            }
            .padding(16)
        }
        .foregroundStyle(Theme.primary)
        .background(Theme.surface)
        .toolbar(.hidden, for: .navigationBar)
        .task {
            do { bots = try await store.bridgeAPI?.vaultStatus() } catch { errorText = AppStore.friendly(error) }
        }
    }
}

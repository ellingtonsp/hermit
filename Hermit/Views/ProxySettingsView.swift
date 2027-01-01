import SwiftUI

/// For a server behind a reverse proxy: the sign-in Hermit keeps, and headers some proxies want instead.
struct ProxySettingsView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    /// From the pairing screen, before Hermit knows a server: the address typed there, shared both ways.
    var pairingAddress: Binding<String>? = nil
    @State private var headers = ProxyAuth.shared.headerText
    @State private var saved = false
    @State private var address = ""
    private var auth: ProxyAuth { ProxyAuth.shared }

    /// The server to sign in to: the paired one, or the address typed here before pairing.
    private var server: URL? {
        let typed = address.trimmingCharacters(in: .whitespacesAndNewlines)
        let text = store.serverURL.isEmpty ? (typed.contains("://") ? typed : "https://" + typed) : store.serverURL
        guard !text.hasSuffix("://"), let url = URL(string: text), url.host() != nil else { return nil }
        return ProxyAuth.root(of: url)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 14) {
                    GlassCircleButton(systemName: "chevron.left", label: "Back") { dismiss() }
                    Text("Proxy Sign-In").font(.system(size: scaled(19)))
                }
                SettingsCard {
                    if let host = auth.signedInHost {
                        SettingsRow(title: "Signed in", subtitle: host, showsChevron: false)
                        CardDivider()
                        Button { Task { await auth.signOut() } } label: {
                            SettingsRow(title: "Sign Out", subtitle: "Hermit asks for the sign-in again next time", showsChevron: false)
                        }
                        .buttonStyle(.plain)
                    } else {
                        if store.serverURL.isEmpty {
                            TextField("Server address, like https://hermes.example.com", text: $address)
                                .font(.system(size: scaled(16)))
                                .keyboardType(.URL)
                                .textContentType(.URL)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .padding(14)
                            CardDivider()
                        }
                        Button {
                            // One sign-in at a time: this takes over from any the app had opened.
                            auth.shownHere = true
                            auth.pending = server
                        } label: {
                            SettingsRow(title: "Sign In", subtitle: "Open your server's sign-in page", showsChevron: false)
                        }
                        .buttonStyle(.plain)
                        .disabled(server == nil || store.isDemo)
                    }
                }
                Text("Most people can skip this. If your Hermes sits behind a reverse proxy with its own sign-in, such as Authelia, Authentik, oauth2-proxy or Pomerium in front of OIDC, Hermit opens that sign-in when it's asked for and keeps the session on this \(Device.name). You can also start it here.\(store.serverURL.isEmpty && auth.signedInHost == nil ? " Enter your server's address, the one the proxy guards, not your sign-in provider's. The proxy sends you on to the provider." : "")")
                    .font(.system(size: scaled(13)))
                    .foregroundStyle(Theme.secondary)
                Text("Extra headers").font(.system(size: scaled(13), weight: .medium)).foregroundStyle(Theme.secondary).padding(.top, 6)
                SettingsCard {
                    TextField("CF-Access-Client-Id: …", text: $headers, axis: .vertical)
                        .lineLimit(3...8)
                        .font(.system(size: scaled(15), design: .monospaced))
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .padding(14)
                }
                HStack {
                    Button(saved ? "Saved" : "Save Headers") {
                        auth.setHeaders(headers)
                        saved = true
                        Haptics.success()
                    }
                    .font(.system(size: scaled(15), weight: .semibold))
                    .disabled(headers == auth.headerText)
                    Spacer()
                }
                Text("One \"Name: value\" per line, sent with every request to your server. For proxies that take a service token instead of a sign-in, such as Cloudflare Access. Kept in the Keychain on this \(Device.name).")
                    .font(.system(size: scaled(13)))
                    .foregroundStyle(Theme.secondary)
            }
            .padding(16)
        }
        .foregroundStyle(Theme.primary)
        .background(Theme.surface)
        .toolbar(.hidden, for: .navigationBar)
        .onChange(of: headers) { saved = false }
        .onAppear { if let pairingAddress, address.isEmpty { address = pairingAddress.wrappedValue } }
        .onChange(of: address) { _, new in pairingAddress?.wrappedValue = new }
        .sheet(isPresented: Binding(get: { auth.shownHere && auth.pending != nil },
                                    set: { if !$0 { auth.pending = nil } }), onDismiss: {
            auth.shownHere = false
            // Started from pairing: once through, back to the code, with the address already filled in.
            if pairingAddress != nil, auth.signedInHost != nil { dismiss() }
        }) {
            if let server = auth.pending { ProxySignInView(server: server).environment(store) }
        }
    }
}

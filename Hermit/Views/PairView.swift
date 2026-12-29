import SwiftUI

/// Pairing, from the first screen and from Settings to add more profiles.
struct PairView: View {
    /// Set on the first screen, which this is a page of.
    var back: (() -> Void)?
    /// They've just run setup on the computer themselves, so there's no prompt to send to a bot.
    var fromSetup = false
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var code = ""
    @State private var url = ""
    @State private var key = ""
    @State private var working = false
    @State private var errorText: String?
    @State private var showManual = false
    @State private var showProxy = false
    @State private var showOther = false
    @State private var address = ""
    @State private var setupCode = ""
    @State private var copied = false
    @State private var showDashboard = false
    @State private var confirmingHost: String?
    @State private var approvedHTTPOrigin: String?

    private var httpServer: URL? {
        let target = showManual ? parsed?.url : (PairingCode.parse(setupCode)?.url ?? SetupReply.address(address))
        guard let target, let url = URL(string: target), url.scheme?.lowercased() == "http" else { return nil }
        return url
    }

    private var needsHTTPApproval: Bool {
        httpServer.map { ServerAddress.origin($0) != approvedHTTPOrigin } ?? false
    }

    @ViewBuilder private var httpOption: some View {
        if let server = httpServer {
            Toggle("Allow HTTP for this server", isOn: Binding(
                get: { approvedHTTPOrigin == ServerAddress.origin(server) },
                set: { approvedHTTPOrigin = $0 ? ServerAddress.origin(server) : nil }))
                .font(.system(size: scaled(16)))
            Text("HTTP relies on your private network for encryption. Use it only over Tailscale or a network you trust. Hermit cannot verify that the connection uses Tailscale.")
                .font(.system(size: scaled(13)))
                .foregroundStyle(Theme.secondary)
        }
    }

    private var parsed: PairingCode? {
        if let pairing = PairingCode.parse(code) { return pairing }
        guard !url.isEmpty, !key.isEmpty else { return nil }
        return PairingCode(url: SetupReply.address(url),
                           bots: [.init(profile: "default", key: key.trimmingCharacters(in: .whitespaces))])
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                if let back {
                    GlassCircleButton(systemName: "chevron.left", label: "Back", action: back)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                Image("HermitMark")
                    .resizable()
                    .frame(width: 96, height: 96)
                    .foregroundStyle(Theme.primary)
                    .padding(.top, back == nil ? 24 : 0)
                    .accessibilityLabel("Hermit")
                Text("Connect to Hermes").font(.system(size: scaled(26), weight: .semibold))
                if !fromSetup { VStack(spacing: 4) {
                    Text("Hermit needs Hermes running on your Mac or a Linux machine, and a way to reach it, such as Tailscale on both.")
                        .font(.system(size: scaled(15)))
                        .foregroundStyle(Theme.secondary)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                    if let tailscale = URL(string: "https://tailscale.com/download") {
                        Link("Get Tailscale", destination: tailscale).font(.system(size: scaled(15), weight: .medium))
                    }
                } }
                VStack(alignment: .leading, spacing: 14) {
                    if !fromSetup {
                        step(1, "Send this setup prompt to your Hermes bot, wherever you already talk to it. Your bots may restart and be offline for a few minutes.")
                        Button {
                            UIPasteboard.general.string = SetupPrompt.text
                            Haptics.step()
                            copied = true
                        } label: {
                            Label(copied ? "Copied" : "Copy Setup Prompt", systemImage: copied ? "checkmark" : "doc.on.doc")
                                .font(.system(size: scaled(17), weight: .medium))
                                .foregroundStyle(Theme.pillText)
                                .frame(maxWidth: .infinity)
                                .frame(height: 50)
                                .background(Theme.pill, in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                    if fromSetup {
                        Text("Type the address and code setup showed on your computer, or copy them there and tap Paste. The code lasts 10 minutes.")
                            .font(.system(size: scaled(16))).foregroundStyle(Theme.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        typed
                    } else {
                        step(2, "When your bot sends an address and a code, copy its whole reply, then tap Paste. The code lasts 10 minutes.")
                    }
                    HStack {
                        Spacer()
                        if working && !showOther && !fromSetup {
                            ProgressView().frame(height: 44)
                        } else {
                            PasteButton(payloadType: String.self) { strings in
                                let text = strings.joined(separator: "\n")
                                Task { @MainActor in pasted(text) }
                            }
                            .buttonBorderShape(.capsule)
                            .controlSize(.large)
                            .tint(Theme.primary)
                        }
                        Spacer()
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if !showOther, !fromSetup { errorLine }
                Button(showOther ? "Hide other ways" : "Other ways to connect") {
                    withAnimation(.snappy) { showOther.toggle() }
                }
                .font(.system(size: scaled(15), weight: .medium))
                .foregroundStyle(Theme.secondary)
                if showOther { otherWays }
                IndependentNote().padding(.top, 8)
            }
            .padding(24)
            .frame(maxWidth: 520)
            .frame(maxWidth: .infinity)
        }
        .foregroundStyle(Theme.primary)
        .background(Theme.background.ignoresSafeArea())
        .sheet(isPresented: $showDashboard) { DashboardSignInView().environment(store) }
        .sheet(isPresented: $showProxy, onDismiss: pairThroughProxy) { NavigationStack { ProxySettingsView(pairingAddress: $address) }.environment(store) }
        .alert("Connect to \(confirmingHost ?? "")?", isPresented: Binding(get: { confirmingHost != nil }, set: { if !$0 { confirmingHost = nil } })) {
            Button("Connect") { claim() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This isn't a Tailscale address. Only connect if it's your own Hermes.")
        }
    }

    @ViewBuilder private var errorLine: some View {
        if let errorText {
            Text(errorText)
                .font(.system(size: scaled(13)))
                .foregroundStyle(Theme.danger)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// The address and code from setup, typed.
    @ViewBuilder private var typed: some View {
        field("Address, like https://your-mac.ts.net:8444", text: $address, secure: false)
            .onChange(of: address) { _, new in absorb(new) }
        field("Code, like ABCD-2345", text: $setupCode, secure: false)
            .onChange(of: setupCode) { _, new in absorb(new) }
        if !showManual { httpOption }
        // Back from a proxy's sign-in: say it worked, and what's left, or the screen looks like nothing happened.
        if let host = ProxyAuth.shared.signedInHost, setupCode.isEmpty,
           URL(string: address.contains("://") ? address : "https://" + address)?.host()?.lowercased() == host.lowercased() {
            Label("Signed in. Now the code from setup.", systemImage: "checkmark.circle.fill")
                .font(.system(size: scaled(14), weight: .medium))
                .foregroundStyle(Theme.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        Button(action: claim) {
            Group {
                if working && !showManual {
                    ProgressView().tint(Theme.pillText)
                } else {
                    Text("Connect").font(.system(size: scaled(18), weight: .medium))
                }
            }
            .foregroundStyle(Theme.pillText)
            .frame(maxWidth: .infinity)
            .frame(height: 54)
            .background(Theme.pill.opacity(canClaim ? 1 : 0.5), in: Capsule())
        }
        .buttonStyle(.plain)
        .disabled(!canClaim || working || needsHTTPApproval)
        errorLine
    }

    @ViewBuilder private var otherWays: some View {
        if !fromSetup { typed }
        Button("Sign In with Hermes Dashboard") { showDashboard = true }
            .font(.system(size: scaled(15), weight: .medium))
            .foregroundStyle(Theme.secondary)
        // Behind a sign-in proxy, its sign-in opens by itself. Headers for one like Cloudflare Access go here first.
        Button("Behind a sign-in proxy?") { showProxy = true }
            .font(.system(size: scaled(15), weight: .medium))
            .foregroundStyle(Theme.secondary)
        Button(showManual ? "Hide manual entry" : "Enter an API key instead") {
            withAnimation(.snappy) { showManual.toggle() }
        }
        .font(.system(size: scaled(15), weight: .medium))
        .foregroundStyle(Theme.secondary)
        if showManual {
            field("Pairing code", text: $code, secure: true)
            Text("or").foregroundStyle(Theme.tertiary)
            field("https://your-mac.ts.net:8444", text: $url, secure: false)
            field("API key", text: $key, secure: true)
            httpOption
            Button(action: connect) {
                Group {
                    if working {
                        ProgressView().tint(Theme.pillText)
                    } else {
                        Text("Connect").font(.system(size: scaled(18), weight: .medium))
                    }
                }
                .foregroundStyle(Theme.pillText)
                .frame(maxWidth: .infinity)
                .frame(height: 54)
                .background(Theme.pill.opacity(parsed == nil ? 0.5 : 1), in: Capsule())
            }
            .buttonStyle(.plain)
            .disabled(parsed == nil || working || needsHTTPApproval)
        }
    }

    private var canClaim: Bool {
        PairingCode.parse(setupCode) != nil || (!address.isEmpty && !setupCode.isEmpty)
    }

    /// A whole reply, or the long pairing code, pasted into either box fills in both.
    private func absorb(_ text: String) {
        if let pairing = PairingCode.parse(text) {
            address = pairing.url
            setupCode = text.trimmingCharacters(in: .whitespacesAndNewlines)
            return
        }
        let found = SetupReply.find(in: text)
        if let foundAddress = found.address, let foundCode = found.code {
            address = foundAddress
            setupCode = foundCode
        }
    }

    private func pasted(_ text: String) {
        errorText = nil
        if PairingCode.parse(text) != nil {
            absorb(text)
            claim()
            return
        }
        let found = SetupReply.find(in: text)
        if let foundAddress = found.address { address = foundAddress }
        if let foundCode = found.code { setupCode = foundCode }
        if let foundAddress = found.address, found.code != nil {
            if URL(string: foundAddress)?.scheme == "http" { showOther = true; return }
            // The usual setup gives a Tailscale name, which only the owner's devices can reach.
            if SetupReply.isTailscale(foundAddress) { claim() } else { confirmingHost = SetupReply.host(foundAddress) }
        } else {
            errorText = fromSetup
                ? "No address and code found yet. Copy both lines from the end of setup, or type them above."
                : "No address and code found yet. Wait for your bot to finish setup, then copy its whole reply and tap Paste again."
        }
    }

    private func step(_ number: Int, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text("\(number)").font(.system(size: scaled(15), weight: .semibold)).foregroundStyle(Theme.tertiary)
            Text(text).font(.system(size: scaled(16))).foregroundStyle(Theme.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func field(_ title: String, text: Binding<String>, secure: Bool) -> some View {
        Group {
            if secure {
                SecureField(title, text: text)
            } else {
                TextField(title, text: text)
                    .keyboardType(.URL)
            }
        }
        .textInputAutocapitalization(.never)
        .autocorrectionDisabled()
        .padding(.horizontal, 16)
        .frame(height: 54)
        .background(Theme.surfaceRaised, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func claim() {
        if needsHTTPApproval { showOther = true; return }
        working = true
        errorText = nil
        Task {
            do {
                if let pairing = PairingCode.parse(setupCode) {
                    try await store.pair(pairing, approvedHTTPOrigin: approvedHTTPOrigin)
                } else {
                    try await store.claim(address: address, code: setupCode, approvedHTTPOrigin: approvedHTTPOrigin)
                }
                Haptics.success()
                dismiss()
            } catch {
                errorText = PairingHelp.message(for: error)
            }
            working = false
        }
    }

    /// Back from signing in at the proxy: a server that takes the proxy's word pairs now, with no code.
    /// Otherwise the code from setup is still the way in, and the screen says so.
    private func pairThroughProxy() {
        guard ProxyAuth.shared.signedInHost != nil, !address.isEmpty, setupCode.isEmpty else { return }
        working = true
        errorText = nil
        Task {
            do {
                if try await store.claimThroughProxy(address: address) {
                    Haptics.success()
                    dismiss()
                }
            } catch let refused as APIError where [401, 403].contains(refused.status) && !refused.message.isEmpty {
                // The server's own words, such as who isn't allowed, say more here than the advice about codes.
                errorText = refused.message
            } catch {
                errorText = PairingHelp.message(for: error)
            }
            working = false
        }
    }

    private func connect() {
        guard let parsed else { return }
        working = true
        errorText = nil
        Task {
            do {
                try await store.pair(parsed, approvedHTTPOrigin: approvedHTTPOrigin)
                Haptics.success()
                dismiss()
            } catch {
                errorText = PairingHelp.message(for: error)
            }
            working = false
        }
    }
}

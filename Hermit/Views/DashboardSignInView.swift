import SwiftUI

/// Sets Hermit up through a Hermes dashboard, for people who'd rather not use a terminal or paste a prompt.
struct DashboardSignInView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var setup = DashboardSetup()
    @State private var address = ""
    @State private var username = ""
    @State private var password = ""
    @State private var work: Task<Void, Never>?

    @State private var approvedHTTPOrigin: String?
    @State private var approvedPairingOrigin: String?

    private var httpDashboard: URL? {
        guard let url = URL(string: address.trimmingCharacters(in: .whitespacesAndNewlines)),
              url.scheme?.lowercased() == "http" else { return nil }
        return url
    }

    private var needsApproval: Bool {
        httpDashboard.map { ServerAddress.origin($0) != approvedHTTPOrigin } ?? false
    }

    private var canStart: Bool { !address.isEmpty && !username.isEmpty && !password.isEmpty && !setup.isWorking && !needsApproval }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                GlassCircleButton(systemName: "xmark", label: "Close") { dismiss() }
                Text("Sign In with Your Dashboard").font(.system(size: scaled(24), weight: .semibold))
                Text("Hermit asks your bot to install its plugin, and you approve each step. Your password is only used for this sign-in.")
                    .foregroundStyle(Theme.secondary)
                input("Dashboard address", text: $address, keyboard: .URL)
                    .disabled(setup.isWorking || setup.pendingPairing != nil)
                if let url = httpDashboard, setup.pendingPairing == nil {
                    httpApproval(url, approved: $approvedHTTPOrigin, sendsPassword: true)
                }
                if setup.pendingPairing == nil {
                    input("Username", text: $username, keyboard: .default).disabled(setup.isWorking)
                    SecureField("Password", text: $password).modifier(FieldStyle()).disabled(setup.isWorking)
                }
                if let status = setup.status, setup.isWorking {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text(status).foregroundStyle(Theme.secondary)
                    }
                }
                if let approval = setup.approval { SetupApprovalCard(setup: setup, approval: approval).id(approval) }
                if let error = setup.errorText { Text(error).font(.system(size: scaled(13))).foregroundStyle(Theme.danger) }
                if let found = setup.pendingPairing, let url = URL(string: found.address) {
                    let isHTTP = url.scheme?.lowercased() == "http"
                    let ready = !isHTTP || approvedPairingOrigin == ServerAddress.origin(url)
                    Text("Is this your server?").font(.headline)
                    Text(DashboardSetup.isSameServer(found.address, as: address)
                         ? "Setup returned a different HTTP address. Approve it before Hermit sends the pairing code."
                         : "Your bot gave an address that isn't your dashboard's. Connect only if you know it's yours, since your chats will go there.")
                        .foregroundStyle(Theme.secondary)
                    Text(url.host() ?? found.address).font(.system(size: scaled(18), weight: .semibold)).textSelection(.enabled)
                    Text(found.address).font(.system(size: scaled(13))).foregroundStyle(Theme.secondary).textSelection(.enabled)
                    if isHTTP { httpApproval(url, approved: $approvedPairingOrigin, sendsPassword: false) }
                    Button {
                        work = Task {
                            await setup.connectPending(store: store, approvedHTTPOrigin: approvedPairingOrigin)
                            if setup.completed { dismiss() }
                        }
                    } label: {
                        Text("Connect to this server")
                            .font(.system(size: scaled(18), weight: .medium))
                            .foregroundStyle(Theme.pillText)
                            .frame(maxWidth: .infinity)
                            .frame(height: 54)
                            .background(Theme.pill.opacity(ready ? 1 : 0.5), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .disabled(setup.isWorking || !ready)
                } else {
                    Button {
                        work = Task {
                            await setup.start(address: address, username: username, password: takePassword(), store: store,
                                              approvedHTTPOrigin: approvedHTTPOrigin)
                            if setup.completed { dismiss() }
                        }
                    } label: {
                        Text("Sign In and Set Up")
                            .font(.system(size: scaled(18), weight: .medium))
                            .foregroundStyle(Theme.pillText)
                            .frame(maxWidth: .infinity)
                            .frame(height: 54)
                            .background(Theme.pill.opacity(canStart ? 1 : 0.5), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .disabled(!canStart)
                }
            }
            .padding(24)
        }
        .foregroundStyle(Theme.primary)
        .background(Theme.background.ignoresSafeArea())
        .interactiveDismissDisabled(setup.isWorking)
        .onDisappear { work?.cancel() }
    }

    /// The field empties as sign-in starts, so the password isn't kept while the bot works.
    private func takePassword() -> String {
        defer { password = "" }
        return password
    }

    private func httpApproval(_ url: URL, approved: Binding<String?>, sendsPassword: Bool) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle("Allow HTTP for this server", isOn: Binding(
                get: { approved.wrappedValue == ServerAddress.origin(url) },
                set: { approved.wrappedValue = $0 ? ServerAddress.origin(url) : nil }))
                .disabled(setup.isWorking)
            Text(sendsPassword
                 ? "HTTP does not encrypt your dashboard password. Use it only over Tailscale or a private network you trust. Hermit cannot verify that Tailscale is carrying this connection."
                 : "HTTP relies on your private network to protect your pairing code and chat. Hermit cannot verify that Tailscale is carrying this connection.")
                .font(.system(size: scaled(13)))
                .foregroundStyle(Theme.secondary)
        }
    }

    private func input(_ title: String, text: Binding<String>, keyboard: UIKeyboardType) -> some View {
        TextField(title, text: text).keyboardType(keyboard).modifier(FieldStyle())
    }
}

/// One step to allow or deny. A new card takes its ID, so its buttons start off again.
private struct SetupApprovalCard: View {
    let setup: DashboardSetup
    let approval: DashboardSetup.Approval
    /// Off for a moment, so a second tap on the last card can't answer one nobody has read.
    @State private var ready = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Your bot wants to run").font(.system(size: scaled(14), weight: .medium)).foregroundStyle(Theme.secondary)
            Text(approval.command)
                .font(.system(size: scaled(14), design: .monospaced))
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
            if let reason = approval.reason {
                Text(reason).font(.system(size: scaled(13))).foregroundStyle(Theme.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if setup.answerFailed {
                Text("Your answer didn't get through. Try again.").font(.system(size: scaled(13))).foregroundStyle(Theme.danger)
            }
            HStack(spacing: 20) {
                Spacer()
                Button("Deny") { setup.answer(approval, allow: false) }.foregroundStyle(Theme.secondary)
                Button("Allow") { setup.answer(approval, allow: true) }.font(.system(size: scaled(16), weight: .semibold))
            }
            .disabled(!ready || setup.answering != nil)
            .opacity(setup.answering == nil ? 1 : 0.5)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.surfaceRaised, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .task {
            try? await Task.sleep(for: .milliseconds(600))
            ready = true
        }
    }
}

private struct FieldStyle: ViewModifier {
    func body(content: Content) -> some View {
        content
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .padding(.horizontal, 16)
            .frame(height: 54)
            .background(Theme.surfaceRaised, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

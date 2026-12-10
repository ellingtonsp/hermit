import SwiftUI

/// Sets Hermit up through a Hermes dashboard, for people who'd rather not use a terminal or paste a prompt.
struct DashboardSignInView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var setup = DashboardSetup()
    @State private var address = ""
    @State private var username = ""
    @State private var password = ""

    private var canStart: Bool { !address.isEmpty && !username.isEmpty && !password.isEmpty && !setup.isWorking }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                GlassCircleButton(systemName: "xmark", label: "Close") { dismiss() }
                Text("Sign In with Your Dashboard").font(.system(size: scaled(24), weight: .semibold))
                Text("Hermit asks your bot to install its plugin, and you approve each step. Your password is only used for this sign-in.")
                    .foregroundStyle(Theme.secondary)
                input("Dashboard address, https://…", text: $address, keyboard: .URL)
                input("Username", text: $username, keyboard: .default)
                SecureField("Password", text: $password).modifier(FieldStyle())
                if let status = setup.status, setup.isWorking {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text(status).foregroundStyle(Theme.secondary)
                    }
                }
                if let approval = setup.approval { approvalCard(approval) }
                if let error = setup.errorText { Text(error).font(.system(size: scaled(13))).foregroundStyle(Theme.danger) }
                Button {
                    Task {
                        await setup.start(address: address, username: username, password: password, store: store)
                        password = ""
                        if setup.errorText == nil { dismiss() }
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
            .padding(24)
        }
        .foregroundStyle(Theme.primary)
        .background(Theme.background.ignoresSafeArea())
        .interactiveDismissDisabled(setup.isWorking)
    }

    private func input(_ title: String, text: Binding<String>, keyboard: UIKeyboardType) -> some View {
        TextField(title, text: text).keyboardType(keyboard).modifier(FieldStyle())
    }

    private func approvalCard(_ approval: DashboardSetup.Approval) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Your bot wants to run").font(.system(size: scaled(14), weight: .medium)).foregroundStyle(Theme.secondary)
            Text(approval.command).font(.system(size: scaled(14), design: .monospaced)).textSelection(.enabled)
            HStack {
                Spacer()
                Button("Deny") { setup.answer(allow: false) }.foregroundStyle(Theme.secondary)
                Button("Allow") { setup.answer(allow: true) }.font(.system(size: scaled(16), weight: .semibold))
            }
        }
        .padding(16)
        .background(Theme.surfaceRaised, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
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

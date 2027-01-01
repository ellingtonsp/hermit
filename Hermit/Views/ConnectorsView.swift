import SwiftUI
import WebKit

/// A bot's connectors: see what's connected, sign in, test, remove, and add your own by URL.
/// Signing in opens the provider's page. It returns to the Mac, which finishes and stores the sign-in.
struct ConnectorsView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var signingIn: (name: String, flow: ConnectorSignIn)?
    @State private var profile = ""
    @State private var list: [Connector]?
    @State private var busy: String?
    @State private var message: String?
    @State private var adding = false
    @State private var catalog: [CatalogConnector] = []
    @State private var filter = ""

    /// `bot` is whose connectors to open on. Without one it's the first paired.
    init(bot profile: String = "") { _profile = State(initialValue: profile) }

    private var api: HermesAPI? { store.api(for: profile) }
    private var botName: String { store.bots.first { $0.profile == profile && $0.usesBotChat }?.name ?? Bot.displayName(for: profile) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 14) {
                    GlassCircleButton(systemName: "chevron.left", label: "Back") { dismiss() }
                    Text("Connectors").font(.system(size: scaled(19)))
                    Spacer()
                    Menu {
                        ForEach(store.pairedProfiles, id: \.self) { candidate in
                            Button(store.bots.first { $0.profile == candidate && $0.usesBotChat }?.name ?? candidate) {
                                profile = candidate
                            }
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Text(botName)
                            Image(systemName: "chevron.up.chevron.down").font(.system(size: scaled(11), weight: .semibold))
                        }
                        .font(.system(size: scaled(15), weight: .medium))
                    }
                }
                if let message {
                    Text(message).font(.system(size: scaled(14))).foregroundStyle(Theme.secondary)
                }
                if let list {
                    SettingsCard {
                        if list.isEmpty {
                            Text("\(botName) has no connectors yet.").foregroundStyle(Theme.tertiary).padding(18)
                        }
                        ForEach(list) { connector in
                            row(connector)
                            if connector != list.last { CardDivider() }
                        }
                    }
                    if !addable.isEmpty {
                        Text("Ready to add").font(.system(size: scaled(14), weight: .medium)).foregroundStyle(Theme.secondary)
                            .padding(.horizontal, 4).padding(.top, 6)
                        HStack(spacing: 8) {
                            Image(systemName: "magnifyingglass").foregroundStyle(Theme.tertiary)
                            TextField("Search \(addable.count) connectors", text: $filter).autocorrectionDisabled()
                        }
                        .padding(.horizontal, 14).frame(height: scaledHeight(40))
                        .background(Theme.fill, in: Capsule())
                        let found = CatalogConnector.matching(filter, in: addable)
                        if found.isEmpty {
                            Text("No connector matches \u{201C}\(filter)\u{201D}. You can add one by its address below.")
                                .font(.system(size: scaled(14))).foregroundStyle(Theme.secondary).padding(.horizontal, 4)
                        } else {
                            SettingsCard {
                                ForEach(found) { entry in
                                    catalogRow(entry)
                                    if entry != found.last { CardDivider() }
                                }
                            }
                        }
                    }
                    Button { adding = true } label: {
                        Label("Add your own by address", systemImage: "plus").font(.system(size: scaled(16), weight: .medium))
                    }
                    .buttonStyle(.plain)
                    .padding(.horizontal, 4)
                    Text("Each bot has its own connectors. After signing in, ask \(botName) for something from it, such as \u{201C}What's due in Linear this week?\u{201D} Sign-ins and keys are stored on your \(Host.name), never on this \(Device.name).")
                        .font(.system(size: scaled(13))).foregroundStyle(Theme.secondary)
                } else {
                    ProgressView().frame(maxWidth: .infinity).padding(.top, 40)
                }
            }
            .padding(16)
        }
        .foregroundStyle(Theme.primary)
        .background(Theme.surface)
        .toolbar(.hidden, for: .navigationBar)
        .task(id: profile) {
            if profile.isEmpty { profile = store.pairedProfiles.first ?? "" }
            await load()
        }
        .sheet(isPresented: Binding(get: { signingIn != nil }, set: { if !$0, let current = signingIn {
            Task { await finish(current.name, flow: current.flow, answer: nil) } } })) {
            if let current = signingIn {
                SignInSheet(title: Connector.titleCase(current.name), start: current.flow.authURL, redirect: current.flow.redirect) { answer in
                    Task { await finish(current.name, flow: current.flow, answer: answer) }
                }
            }
        }
        .sheet(isPresented: $adding) {
            AddConnectorView(botName: botName) { name, url, auth, key in
                await add(name: name, url: url, auth: auth, key: key)
            }
        }
    }

    /// Hermes' own connectors this bot doesn't have yet.
    private var addable: [CatalogConnector] {
        let installed = Set((list ?? []).map(\.name))
        return catalog.filter { !$0.installed && !installed.contains($0.name) }
    }

    private func catalogRow(_ entry: CatalogConnector) -> some View {
        HStack(spacing: 12) {
            AppTile(app: entry.title, url: entry.url)
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.title).font(.system(size: scaled(16)))
                Text(entry.description).font(.system(size: scaled(13))).foregroundStyle(Theme.secondary).lineLimit(2)
            }
            Spacer(minLength: 8)
            Button(busy == entry.name ? "Adding…" : "Add") { Task { await addPreset(entry) } }
                .font(.system(size: scaled(15), weight: .semibold))
                .buttonStyle(.bordered)
                .disabled(busy != nil)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    /// Adds it, then signs in right away if the service needs it.
    private func addPreset(_ entry: CatalogConnector) async {
        guard let api else { return }
        busy = entry.name
        message = nil
        do {
            try await api.addPresetConnector(entry.name)
            let test = try? await api.testConnector(entry.name)
            busy = nil
            await load()
            if test?.oauthNeeded == true || test?.ok == false {
                await signIn(entry.name)
            } else {
                message = "Added \(entry.title)."
                Haptics.success()
            }
        } catch {
            busy = nil
            message = AppStore.friendly(error)
        }
    }

    private func row(_ connector: Connector) -> some View {
        HStack(spacing: 12) {
            AppTile(app: connector.title, url: connector.url)
            VStack(alignment: .leading, spacing: 2) {
                Text(connector.title).font(.system(size: scaled(17)))
                Text(busy == connector.name ? "Working…" : connector.summary)
                    .font(.system(size: scaled(13)))
                    .foregroundStyle(connector.needsSignIn || connector.status == "failed" ? Theme.danger : Theme.secondary)
            }
            Spacer()
            if connector.needsSignIn {
                Button("Sign in") { Task { await signIn(connector.name) } }
                    .font(.system(size: scaled(15), weight: .semibold))
                    .buttonStyle(.prominent)
                    .disabled(busy != nil)
            }
            Menu {
                if connector.auth == "oauth" {
                    Button("Sign in again", systemImage: "person.badge.key") { Task { await signIn(connector.name) } }
                }
                Button("Test", systemImage: "checkmark.circle") { Task { await test(connector.name) } }
                if connector.plugin == nil {
                    Button("Remove", systemImage: "trash", role: .destructive) { Task { await remove(connector.name) } }
                }
            } label: {
                Image(systemName: "ellipsis").font(.system(size: scaled(16), weight: .semibold)).frame(width: 32, height: 32)
            }
            .disabled(busy != nil)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private func load() async {
        guard let api else { return }
        do { list = try await api.connectors() }
        catch { message = AppStore.friendly(error); list = [] }
        if let found = try? await api.connectorCatalog() { catalog = found }
    }

    private func signIn(_ name: String) async {
        guard let api else { return }
        busy = name
        message = nil
        do {
            signingIn = (name, try await api.startConnectorSignIn(name))
        } catch {
            message = AppStore.friendly(error)
            busy = nil
        }
    }

    /// The provider sent the browser back with a code. The Mac finishes the sign-in and loads the tools.
    private func finish(_ name: String, flow: ConnectorSignIn, answer: [String: String]?) async {
        signingIn = nil
        defer { busy = nil }
        guard let api, let answer else {
            message = "Sign-in cancelled."
            return
        }
        do {
            try await api.finishConnectorSignIn(name, session: flow.session, answer: answer)
            for _ in 0..<30 {
                let poll = try await api.pollConnectorSignIn(name, session: flow.session)
                if poll.status == "approved" {
                    message = "Signed in to \(Connector.titleCase(name))."
                    Haptics.success()
                    break
                }
                if poll.status == "error" {
                    message = poll.errorMessage ?? "That sign-in didn't finish."
                    break
                }
                try await Task.sleep(for: .seconds(2))
            }
        } catch {
            message = AppStore.friendly(error)
        }
        await load()
    }

    private func test(_ name: String) async {
        guard let api else { return }
        busy = name
        defer { busy = nil }
        do {
            let result = try await api.testConnector(name)
            message = result.ok ? "\(Connector.titleCase(name)) is working." : (result.oauthNeeded == true ? "\(Connector.titleCase(name)) needs sign-in." : result.error ?? "\(Connector.titleCase(name)) didn't respond.")
        } catch {
            message = AppStore.friendly(error)
        }
        await load()
    }

    private func remove(_ name: String) async {
        guard let api else { return }
        busy = name
        defer { busy = nil }
        do { try await api.removeConnector(name) } catch { message = AppStore.friendly(error) }
        await load()
    }

    private func add(name: String, url: String, auth: String, key: String?) async -> String? {
        guard let api else { return "Pair this bot first." }
        do {
            try await api.addConnector(name: name, url: url, auth: auth, key: key)
        } catch {
            return AppStore.friendly(error)
        }
        await load()
        if auth == "oauth" { await signIn(name.lowercased()) }
        return nil
    }
}

extension Connector {
    static func titleCase(_ name: String) -> String {
        name.split(whereSeparator: { $0 == "-" || $0 == "_" }).map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined(separator: " ")
    }
}

/// Your own connector, by its URL. Most use sign-in. Some take an API key instead.
struct AddConnectorView: View {
    let botName: String
    let add: (String, String, String, String?) async -> String?
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var url = "https://"
    @State private var auth = "oauth"
    @State private var key = ""
    @State private var saving = false
    @State private var errorText: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name, such as linear", text: $name)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                    TextField("https://", text: $url)
                        .textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.URL)
                } footer: {
                    Text("The connector's MCP address, from the service's docs.")
                }
                Section("How it signs in") {
                    Picker("Sign-in", selection: $auth) {
                        Text("Sign in with the service").tag("oauth")
                        Text("API key").tag("header")
                        Text("No sign-in").tag("none")
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                    if auth == "header" {
                        SecureField("API key", text: $key)
                    }
                }
                if let errorText {
                    Text(errorText).foregroundStyle(Theme.danger)
                }
            }
            .navigationTitle("Add to \(botName)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(saving ? "Adding…" : "Add") {
                        saving = true
                        Task {
                            errorText = await add(name, url, auth, auth == "header" ? key : nil)
                            saving = false
                            if errorText == nil { dismiss() }
                        }
                    }
                    .disabled(saving || name.isEmpty || url.count < 10)
                }
            }
        }
    }
}

/// The provider's sign-in page, in the app, so the redirect back to the Mac's loopback address can be
/// caught before it loads. Google doesn't allow its sign-in inside apps, so those need the Mac.
struct SignInSheet: View {
    let title: String
    let start: String
    let redirect: String
    let done: ([String: String]?) -> Void

    var body: some View {
        NavigationStack {
            SignInWebView(start: start, redirect: redirect, done: done)
                .ignoresSafeArea(edges: .bottom)
                .navigationTitle("Sign in to \(title)")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { done(nil) } }
                }
        }
    }
}

struct SignInWebView: UIViewRepresentable {
    let start: String
    let redirect: String
    let done: ([String: String]?) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(redirect: redirect, done: done) }

    func makeUIView(context: Context) -> WKWebView {
        let view = WKWebView(frame: .zero, configuration: WKWebViewConfiguration())
        view.navigationDelegate = context.coordinator
        if let url = URL(string: start) { view.load(URLRequest(url: url)) }
        return view
    }

    func updateUIView(_ view: WKWebView, context: Context) {}

    final class Coordinator: NSObject, WKNavigationDelegate {
        let redirect: String
        let done: ([String: String]?) -> Void
        private var finished = false

        init(redirect: String, done: @escaping ([String: String]?) -> Void) {
            self.redirect = redirect
            self.done = done
        }

        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
            guard let url = action.request.url, url.absoluteString.hasPrefix(redirect) else { return .allow }
            let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
            let answer = Dictionary(items.compactMap { item in item.value.map { (item.name, $0) } }) { first, _ in first }
            if !finished {
                finished = true
                await MainActor.run { done(answer) }
            }
            return .cancel
        }
    }
}

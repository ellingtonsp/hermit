import SwiftUI
import WebKit

/// Under a chat's header: the line the bot pinned, and a button for each of its mini apps.
struct PinnedRow: View {
    let profile: String
    let status: PinnedStatus?
    let apps: [MiniApp]
    let openStatus: () -> Void
    let configure: () -> Void
    let openApp: (MiniApp) -> Void
    @AppStorage(HiddenMiniApps.key) private var hidden = ""

    /// A status that opens an app already is that app's button, so it isn't shown twice. Apps the owner hid
    /// stay in the chat's menu.
    private var buttons: [MiniApp] {
        apps.filter { $0.name != status?.app && !HiddenMiniApps.isHidden($0.name, profile: profile, in: hidden) }
            .prefix(3).map { $0 }
    }

    var body: some View {
        if status != nil || !buttons.isEmpty {
            HStack(spacing: 8) {
                if let status {
                    Button(action: status.url == nil && status.app == nil ? configure : openStatus) {
                        HStack(spacing: 6) {
                            Image(systemName: "pin.fill").font(.system(size: scaled(10), weight: .semibold)).foregroundStyle(Theme.tertiary)
                                .accessibilityHidden(true)
                            Text(status.text)
                                .font(.system(size: scaled(13), weight: .medium).monospacedDigit())
                                .foregroundStyle(Theme.primary)
                                .lineLimit(1)
                                .contentTransition(.opacity)
                            if status.url != nil || status.app != nil {
                                Image(systemName: "chevron.right").font(.system(size: scaled(9), weight: .bold)).foregroundStyle(Theme.tertiary)
                                    .accessibilityHidden(true)
                            }
                        }
                        .padding(.horizontal, 12)
                        .frame(height: scaledHeight(32))
                        .glass(Capsule())
                    }
                    .buttonStyle(.plain)
                    .contextMenu { Button("Status Bar Settings", systemImage: "slider.horizontal.3", action: configure) }
                    .accessibilityLabel("Pinned: \(status.text)")
                    .animation(.easeInOut(duration: 0.25), value: status.text)
                }
                ForEach(buttons) { app in
                    Button { openApp(app) } label: {
                        HStack(spacing: 5) {
                            Image(systemName: app.symbol).font(.system(size: scaled(12), weight: .semibold))
                            // With a status beside it there's only room for the icon.
                            if status == nil { Text(app.title).font(.system(size: scaled(13), weight: .medium)).lineLimit(1) }
                        }
                        .foregroundStyle(Theme.primary)
                        .padding(.horizontal, status == nil ? 12 : 10)
                        .frame(height: scaledHeight(32))
                        .glass(Capsule())
                    }
                    .buttonStyle(.plain)
                    .contextMenu {
                        Button("Hide from Chat Bar", systemImage: "eye.slash") {
                            withAnimation(.snappy) { hidden = HiddenMiniApps.set(app.name, hidden: true, profile: profile, in: hidden) }
                        }
                    }
                    .accessibilityLabel("Open \(app.title)")
                    .accessibilityAction(named: "Hide from Chat Bar") {
                        hidden = HiddenMiniApps.set(app.name, hidden: true, profile: profile, in: hidden)
                    }
                }
            }
            .padding(.horizontal, Theme.gutter)
        }
    }
}

/// Mini apps the owner took off the row under a chat's header. They stay in the chat's menu and in Settings.
/// One stored line per app, "profile/name", so a view can watch it with a single AppStorage key.
enum HiddenMiniApps {
    static let key = "hiddenMiniApps"

    static func isHidden(_ app: String, profile: String, in stored: String) -> Bool {
        stored.split(separator: "\n").contains { $0 == "\(profile)/\(app)" }
    }

    static func set(_ app: String, hidden: Bool, profile: String, in stored: String) -> String {
        var lines = stored.split(separator: "\n").map(String.init).filter { $0 != "\(profile)/\(app)" }
        if hidden { lines.append("\(profile)/\(app)") }
        return lines.joined(separator: "\n")
    }
}

/// A mini app waiting to be shown.
struct MiniAppLaunch: Identifiable {
    let id = UUID()
    let app: MiniApp
}

/// Shows one mini app. The page comes from the bot's own folder on the Mac and can reach nothing else.
struct MiniAppSheet: View {
    let app: MiniApp
    let bot: Bot
    /// The page asked to send this to the bot, as if the owner had typed it.
    let send: (String) -> Void
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme
    @Environment(\.openURL) private var openURL
    @State private var address: URL?
    @State private var errorText: String?
    @State private var reload = 0
    @State private var detent = PresentationDetent.large
    @State private var server: MiniAppServer?
    @State private var showServer = false
    @State private var asking: MiniAppMessage?

    var body: some View {
        NavigationStack {
            Group {
                if let server, server.needsOK {
                    // A server the owner hasn't allowed yet. Nothing runs until they do.
                    MiniAppServerPanel(app: app, bot: bot, server: server) { now in
                        self.server = now
                        if !now.needsOK { Task { await open() } }
                    }
                } else if let address {
                    MiniAppWeb(address: address, isDark: scheme == .dark, reload: reload) { message in
                        switch message {
                        case .close: dismiss()
                        // A page's script can ask for these with no tap, and the page shows whatever the bot or
                        // its server put there. So the owner sees the message or the site before either happens.
                        case .send(let text): asking = .send(text)
                        case .open(let url): asking = .open(url)
                        case .haptic: Haptics.tap()
                        case .status(let values):
                            // The owner can switch mini apps off for the bar, and then the Mac refuses this.
                            Task { try? await store.api(for: bot.profile)?.setBarValues(app: app.name, values: values) }
                        }
                    }
                    .ignoresSafeArea(edges: .bottom)
                } else if let errorText {
                    VStack(spacing: 14) {
                        Image(systemName: "square.grid.2x2").font(.system(size: scaled(32))).foregroundStyle(Theme.tertiary)
                        Text(errorText).font(.system(size: scaled(16))).foregroundStyle(Theme.secondary).multilineTextAlignment(.center)
                        Button("Try Again") { Task { await open() } }.font(.system(size: scaled(16), weight: .medium))
                    }
                    .padding(32)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .background(Theme.background)
            .navigationTitle(app.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } }
                ToolbarItem(placement: .primaryAction) {
                    if app.server == nil {
                        Button("Reload", systemImage: "arrow.clockwise") { reload += 1 }.disabled(address == nil)
                    } else {
                        Menu("More", systemImage: "ellipsis") {
                            Button("Reload", systemImage: "arrow.clockwise") { reload += 1 }.disabled(address == nil)
                            Button("Server", systemImage: "server.rack") { showServer = true }
                        }
                    }
                }
            }
            .sheet(isPresented: $showServer) {
                NavigationStack {
                    MiniAppServerPanel(app: app, bot: bot, server: server) { now in
                        server = now
                        reload += 1
                    }
                    .navigationTitle("Server")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { showServer = false } } }
                }
                .environment(store)
            }
        }
        .alert(askTitle, isPresented: Binding(get: { asking != nil }, set: { if !$0 { asking = nil } }), presenting: asking) { request in
            switch request {
            case .send(let text):
                Button("Send") {
                    dismiss()
                    send(text)
                }
            case .open(let url):
                Button("Open") { openURL(url) }
            default:
                EmptyView()
            }
            Button("Cancel", role: .cancel) {}
        } message: { request in
            switch request {
            case .send(let text): Text(text.count > 300 ? String(text.prefix(300)) + "…" : text)
            case .open(let url): Text(url.absoluteString.count > 200 ? String(url.absoluteString.prefix(200)) + "…" : url.absoluteString)
            default: Text("")
            }
        }
        // Full height to start, and it can be pulled down to half to keep the chat in view.
        .presentationDetents([.medium, .large], selection: $detent)
        .task { await open() }
    }

    private var askTitle: String {
        switch asking {
        case .send: "Send this to \(bot.name)?"
        case .open(let url): "Open \(url.host() ?? "this site")?"
        default: ""
        }
    }

    private func open() async {
        errorText = nil
        guard let api = store.api(for: bot.profile) else {
            errorText = "\(bot.name) isn't connected."
            return
        }
        if app.server != nil, server == nil || server?.needsOK == true {
            // Older Mac setups don't know about servers, and then the page just loads.
            server = try? await api.miniAppServer(app.name)
            if server?.needsOK == true { return }
        }
        do {
            address = try await api.openMiniApp(app.name).url
        } catch let error as APIError where error.status == 404 && error.message.hasPrefix("Request failed") {
            errorText = "Your \(Host.name)'s Hermit setup is too old for mini apps. Update it in Settings, then try again."
        } catch {
            errorText = AppStore.friendly(error)
        }
    }
}

/// What a mini app's page may ask the app to do. Anything else it sends is ignored.
enum MiniAppMessage: Equatable {
    case close
    case send(String)
    case open(URL)
    case haptic
    /// Values for the bot's status bar, by name. An empty value removes that name.
    case status([String: String])

    /// Reads one message from the page. The page is a bot's own file, so nothing in it is trusted:
    /// a message to send is capped, and a link has to be an ordinary web link.
    static func parse(_ body: Any) -> MiniAppMessage? {
        guard let fields = body as? [String: Any], let kind = fields["type"] as? String else { return nil }
        switch kind {
        case "close": return .close
        case "haptic": return .haptic
        case "send":
            let text = (fields["text"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            return text.isEmpty ? nil : .send(String(text.prefix(4000)))
        case "status":
            guard let raw = fields["values"] as? [String: Any] else { return nil }
            var values: [String: String] = [:]
            for (key, value) in raw.sorted(by: { $0.key < $1.key }).prefix(8) {
                let text = (value as? String) ?? (value as? NSNumber)?.stringValue
                guard let text, key.count <= 24 else { continue }
                values[key.lowercased()] = String(text.prefix(40))
            }
            return values.isEmpty ? nil : .status(values)
        case "open":
            guard let raw = fields["url"] as? String, let url = URL(string: raw), url.scheme == "https" else { return nil }
            return .open(url)
        default: return nil
        }
    }
}

private struct MiniAppWeb: UIViewRepresentable {
    let address: URL
    let isDark: Bool
    let reload: Int
    let handle: (MiniAppMessage) -> Void

    /// What every page gets: `window.hermit`, and the app's colours as CSS variables that follow light and dark.
    static func bridge(isDark: Bool) -> String {
        let colors = isDark
            ? ["bg": "#131314", "surface": "#222224", "text": "#f0f0f0", "secondary": "#8a8a8e", "accent": "#f0f0f0", "on-accent": "#121212",
               "separator": "#2c2c2e", "danger": "#ff6961", "success": "#30d158"]
            : ["bg": "#f7f7f8", "surface": "#ffffff", "text": "#121212", "secondary": "#737378", "accent": "#121212", "on-accent": "#ffffff",
               "separator": "#e5e5ea", "danger": "#d70015", "success": "#248a3d"]
        let css = colors.sorted { $0.key < $1.key }.map { "--hermit-\($0.key): \($0.value);" }.joined(separator: " ")
        return """
        (function () {
          var post = function (message) { window.webkit.messageHandlers.hermit.postMessage(message); };
          window.hermit = {
            colorScheme: "\(isDark ? "dark" : "light")",
            close: function () { post({ type: "close" }); },
            send: function (text) { post({ type: "send", text: String(text) }); },
            openLink: function (url) { post({ type: "open", url: String(url) }); },
            haptic: function () { post({ type: "haptic" }); },
            setStatus: function (values) { post({ type: "status", values: values }); }
          };
          // One style element, replaced when the phone switches between light and dark.
          var style = document.getElementById("hermit-theme") || document.createElement("style");
          style.id = "hermit-theme";
          // The accent is near white in dark and near black in light, so anything on it needs its partner
          // colour. Buttons get both by default, at no specificity, so a page's own rule always wins.
          style.textContent = ":root { \(css) color-scheme: \(isDark ? "dark" : "light"); }" +
            " :where(button, input[type=button], input[type=submit]) { background: var(--hermit-accent); color: var(--hermit-on-accent);" +
            " border: 0; border-radius: 12px; min-height: 44px; padding: 0 16px; font: inherit; font-weight: 600; }" +
            " :where(button:disabled) { opacity: 0.4; }";
          document.documentElement.appendChild(style);
          window.dispatchEvent(new Event("hermit:theme"));
        })();
        """
    }

    func makeCoordinator() -> Coordinator { Coordinator(address: address, handle: handle) }

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        // Nothing a mini app stores outlives the sheet, and one app can't see another's.
        configuration.websiteDataStore = .nonPersistent()
        configuration.userContentController.addUserScript(
            WKUserScript(source: Self.bridge(isDark: isDark), injectionTime: .atDocumentStart, forMainFrameOnly: true))
        configuration.userContentController.add(context.coordinator, name: "hermit")
        let view = WKWebView(frame: .zero, configuration: configuration)
        view.navigationDelegate = context.coordinator
        view.isOpaque = false
        view.backgroundColor = .clear
        view.scrollView.contentInsetAdjustmentBehavior = .always
        if DemoServer.handles(URLRequest(url: address)) {
            // A demo's mini app is a page kept in the app, so the web view never goes looking for a Mac.
            view.loadHTMLString(DemoServer.page(for: address), baseURL: nil)
        } else {
            // Behind a sign-in proxy, the app's private store starts without the proxy's session, and the proxy
            // would answer with its login page. So that session is copied in first, for this server only.
            let cookies = HTTPCookieStorage.shared.cookies(for: address) ?? []
            var request = URLRequest(url: address, cachePolicy: .reloadIgnoringLocalAndRemoteCacheData)
            for (name, value) in ProxyAuth.extraHeaders { request.setValue(value, forHTTPHeaderField: name) }
            Task { @MainActor in
                for cookie in cookies { await configuration.websiteDataStore.httpCookieStore.setCookie(cookie) }
                view.load(request)
            }
        }
        context.coordinator.reload = reload
        context.coordinator.isDark = isDark
        return view
    }

    func updateUIView(_ view: WKWebView, context: Context) {
        context.coordinator.handle = handle
        if context.coordinator.isDark != isDark {
            // The page keeps running, so its colours are swapped in place and it's told they changed.
            context.coordinator.isDark = isDark
            view.configuration.userContentController.removeAllUserScripts()
            view.configuration.userContentController.addUserScript(
                WKUserScript(source: Self.bridge(isDark: isDark), injectionTime: .atDocumentStart, forMainFrameOnly: true))
            view.evaluateJavaScript(Self.bridge(isDark: isDark))
        }
        if context.coordinator.reload != reload {
            context.coordinator.reload = reload
            if DemoServer.handles(URLRequest(url: address)) {
                view.loadHTMLString(DemoServer.page(for: address), baseURL: nil)
            } else {
                view.reload()
            }
        }
    }

    static func dismantleUIView(_ view: WKWebView, coordinator: Coordinator) {
        view.configuration.userContentController.removeScriptMessageHandler(forName: "hermit")
    }

    final class Coordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
        let address: URL
        var handle: (MiniAppMessage) -> Void
        var reload = 0
        var isDark = false

        init(address: URL, handle: @escaping (MiniAppMessage) -> Void) {
            self.address = address
            self.handle = handle
        }

        /// The folder the app was opened from. Its ticket is part of the path, so this is the app's whole world.
        private var home: String { address.deletingLastPathComponent().absoluteString }

        func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
            guard message.frameInfo.isMainFrame, let parsed = MiniAppMessage.parse(message.body) else { return }
            handle(parsed)
        }

        /// The web view stays inside the app's own folder. A link elsewhere opens outside, if it's a web link.
        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
            guard let url = action.request.url else { return .cancel }
            if MiniAppWeb.stays(url, inside: home) { return .allow }
            if let asked = MiniAppRules.leaving(url, type: action.navigationType) { handle(asked) }
            // The server's proxy sending the app off to its sign-in: the session ran out, so ask for it again.
            if action.navigationType == .other, action.targetFrame?.isMainFrame == true,
               url.host()?.lowercased() != address.host()?.lowercased() || url.path.contains("/oauth2/") {
                ProxyAuth.needsSignIn(for: address)
            }
            return .cancel
        }
    }

    /// True for an address inside the mini app's own folder, and for nothing else.
    static func stays(_ url: URL, inside home: String) -> Bool {
        url.scheme == "about" || (url.absoluteString.hasPrefix(home) && !url.absoluteString.contains(".."))
    }
}

enum MiniAppRules {
    /// Exposed for tests: whether the web view may load this address for an app opened from `home`.
    static func stays(_ url: URL, inside home: String) -> Bool { MiniAppWeb.stays(url, inside: home) }

    /// What a link out of the page does. It's asked about like any other address: a page's script can press its
    /// own links, and WebKit reports that just as it does a tap.
    static func leaving(_ url: URL, type: WKNavigationType) -> MiniAppMessage? {
        type == .linkActivated && url.scheme == "https" ? .open(url) : nil
    }

    /// Exposed for tests: the script that gives a page its colours.
    static func theme(isDark: Bool) -> String { MiniAppWeb.bridge(isDark: isDark) }
}

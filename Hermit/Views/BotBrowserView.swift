import SwiftUI
import UIKit

/// A tab of the bot browser, live, for when a bot needs you: a captcha, a sign-in, a look before it acts.
/// Two ways to use it: Touch, where a tap clicks where you tap and a swipe scrolls, and Trackpad, where a finger
/// moves a cursor, a tap clicks under it and two fingers scroll. In both, touching and holding then moving
/// drags, for sliders. A preview: see docs/BOT-BROWSER.md.
struct BotBrowserView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.verticalSizeClass) private var height
    @AppStorage("botBrowser.trackpad") private var trackpad = false
    /// The tab you last watched, opened again from Home rather than whatever tab a bot opened last.
    @AppStorage("botBrowser.lastTab") private var lastWatched = ""
    @State private var tabs: [BrowserTab] = []
    /// The tab that opened the one shown, to come back to when it closes.
    @State private var following: String?
    @State private var tab: String?
    @State private var image: UIImage?
    @State private var pageSize: CGSize = .zero
    @State private var control = LiveControl(.page)
    @State private var address = ""
    @State private var errorText: String?
    @State private var area: CGSize = .zero
    /// The trackpad's cursor, as fractions of the page.
    @State private var cursor = CGPoint(x: 0.5, y: 0.4)
    /// A mouse is over the page, so no cursor is drawn.
    @State private var mouse = false
    @State private var scrollDebt: CGSize = .zero
    @State private var lastTap: (time: Date, at: CGPoint) = (.distantPast, .zero)
    @State private var signingIn = false
    @State private var notice: String?
    /// The address bar opens its address in a new tab, after +.
    @State private var newTab = false
    @FocusState private var editingAddress: Bool

    /// Opens on a tab of this site, when a card sent you here.
    var site: String? = nil
    /// Opens on this very tab, when it's still open.
    var preferredTab: String? = nil

    private var api: HermesAPI? { store.bridgeAPI }

    /// A page asking for a passkey. This browser has none and no way to reach a phone's, and the prompt Chrome
    /// opens for it is drawn outside the page, so it never shows here and the page stops answering.
    private var wantsPasskey: Bool {
        guard let title = current?.title.lowercased() else { return false }
        return ["passkey", "fingerprint, face", "screen lock", "security key"].contains { title.contains($0) }
    }

    private var sideways: Bool { height == .compact }

    private var close: some View {
        GlassCircleButton(systemName: "xmark", label: "Close the bot browser") { dismiss() }
    }

    @ViewBuilder private var shrink: some View {
        if let tab {
            // The page goes on small in a corner, over the chats, while you do something else.
            GlassCircleButton(systemName: "pip.enter", label: "Shrink to a small picture") {
                Haptics.tap()
                BrowserPiP.shared.show(tab: tab)
                dismiss()
            }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            if !sideways {
                HStack(spacing: 12) {
                    close
                    Text(current?.title.isEmpty == false ? current!.title : "Bot browser")
                        .font(.system(size: scaled(16), weight: .semibold)).lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    shrink
                    if !Device.isMac {
                        Picker("Navigation", selection: $trackpad) {
                            Image(systemName: "hand.tap").tag(false).accessibilityLabel("Touch")
                            Image(systemName: "rectangle.and.hand.point.up.left").tag(true).accessibilityLabel("Trackpad")
                        }
                        .pickerStyle(.segmented)
                        .frame(width: 104)
                    }
                }
                .padding(.horizontal, 16).padding(.vertical, 10)
            }

            if wantsPasskey {
                HStack(spacing: 10) {
                    Image(systemName: "person.badge.key").foregroundStyle(Theme.secondary)
                    Text("This browser can't use a passkey. Tap Try another way on the page.")
                        .font(.system(size: scaled(14))).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    Button("Unstick") { closePrompt() }
                        .font(.system(size: scaled(14), weight: .semibold))
                }
                .padding(.horizontal, 16).padding(.vertical, 10)
                .background(Theme.surfaceRaised)
            }

            HStack(spacing: 0) {
                GeometryReader { geometry in
                    ZStack(alignment: .top) {
                        Color.black
                        if let image {
                            let shown = CGSize(width: geometry.size.width,
                                               height: geometry.size.width * image.size.height / max(image.size.width, 1))
                            ZStack(alignment: .topLeading) {
                                Image(uiImage: image).resizable().interpolation(.medium)
                                LiveSurface(control: control) { handle($0, in: shown) }
                                if trackpad, !mouse, !Device.isMac {
                                    Circle().fill(.white).frame(width: 14, height: 14)
                                        .overlay(Circle().stroke(.black, lineWidth: 2))
                                        .shadow(radius: 2)
                                        .offset(x: cursor.x * shown.width - 7, y: cursor.y * shown.height - 7)
                                        .allowsHitTesting(false)
                                }
                            }
                            .frame(width: shown.width, height: shown.height)
                        } else if let errorText {
                            // On the page's black, in both modes: Theme.secondary was dark grey on black in light mode.
                            VStack(spacing: 14) {
                                Text(errorText).font(.system(size: scaled(15))).foregroundStyle(.white.opacity(0.8))
                                    .multilineTextAlignment(.center)
                                Button("Try again") {
                                    self.errorText = nil
                                    Task { await loadTabs() }
                                }
                                .font(.system(size: scaled(15), weight: .semibold))
                                .foregroundStyle(.white)
                            }
                            .padding(24)
                            .frame(maxHeight: .infinity)
                        } else {
                            ProgressView().tint(.white).frame(maxHeight: .infinity)
                        }
                    }
                    .frame(width: geometry.size.width, height: geometry.size.height, alignment: .top)
                    .clipped()
                    .onAppear { area = geometry.size }
                    .onChange(of: geometry.size) { _, size in area = size }
                }
                .onChange(of: area) { _, size in fit(size) }
                if sideways {
                    VStack(spacing: 8) {
                        close
                        GlassCircleButton(systemName: control.typing ? "keyboard.chevron.compact.down" : "keyboard",
                                          label: control.typing ? "Hide the keyboard" : "Keyboard") { control.typing.toggle() }
                        if !control.typing {
                            GlassCircleButton(systemName: "chevron.backward", label: "Back") { navigate("back") }
                            GlassCircleButton(systemName: trackpad ? "rectangle.and.hand.point.up.left" : "hand.tap",
                                              label: trackpad ? "Click where you tap" : "Use as a trackpad") { trackpad.toggle() }
                            shrink
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 8).padding(.top, 10)
                }
            }

            if !sideways || control.typing {
                LiveKeyBar(control: control) {
                    Button { signingIn = true } label: { LiveKeyCap { Image(systemName: "key.fill") } }
                        .accessibilityLabel("Sign in with your passwords")
                        .disabled(current == nil)
                }
            }

            if !sideways { addressBar }
        }
        .foregroundStyle(Theme.primary)
        .background(Theme.surface)
        .toolbar(.hidden, for: .navigationBar)
        .liveNotice(notice, top: sideways ? 14 : wantsPasskey ? 140 : 70)
        .sheet(isPresented: $signingIn) {
            if let current {
                BrowserSignInSheet(tab: current) { said in signingIn = false; show(said) }
                    // On a Mac a sheet over a full-screen page doesn't inherit it, and reading it there crashes.
                    .environment(store)
                    .presentationDetents([.medium, .large])
                    .presentationDragIndicator(.visible)
            }
        }
        .task { await loadTabs() }
        .task(id: tab) { await stream() }
        .onChange(of: tab) { old, new in
            // The tab left behind goes back to its own size, for the bot that's using it.
            if let old, old != new { send(old, ["kind": "unfit"]) }
            if let new { lastWatched = new }
            control.tab = new
        }
        .onDisappear {
            control.up(at: cursor)
            if let tab { send(tab, ["kind": "unfit"]) }
        }
        // One picture of the browser at a time: the small one steps aside for this.
        .onAppear { BrowserPiP.shared.fullViewOpened() }
        .onDisappear { BrowserPiP.shared.fullViewClosed() }
        .rotates()
    }

    /// The browser's own controls: back, forward, reload, the address, a new tab, and the tabs.
    private var addressBar: some View {
        HStack(spacing: 14) {
            Button { navigate("back") } label: { Image(systemName: "chevron.backward") }
                .accessibilityLabel("Back")
            Button { navigate("forward") } label: { Image(systemName: "chevron.forward") }
                .accessibilityLabel("Forward")
            Button { navigate("reload") } label: { Image(systemName: "arrow.clockwise") }
                .accessibilityLabel("Reload")
            TextField(newTab ? "New tab: an address" : (current?.url ?? "Address"), text: $address)
                .font(.system(size: scaled(14)))
                .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                .submitLabel(.go)
                .focused($editingAddress)
                .onSubmit { go() }
                .padding(.horizontal, 10).padding(.vertical, 7)
                .background(Theme.fill, in: Capsule())
            Button { newTab = true; address = ""; editingAddress = true } label: { Image(systemName: "plus") }
                .accessibilityLabel("New tab")
            // The actions come first and the menu keeps them nearest the button, so a long list of tabs
            // doesn't push them out of reach.
            Menu {
                Section {
                    Button("Close this tab", systemImage: "xmark", role: .destructive) { closeTab() }
                        .disabled(tab == nil)
                    Button("Close Chrome's prompt", systemImage: "xmark.rectangle") { closePrompt() }
                }
                Section("Tabs") {
                    ForEach(tabs) { item in
                        // The title, and the site underneath: two "Example Domain" rows read the same.
                        Button { tab = item.id } label: {
                            if item.id == tab {
                                Label(item.title.isEmpty ? item.url : item.title, systemImage: "checkmark")
                            } else {
                                Text(item.title.isEmpty ? item.url : item.title)
                            }
                            // And the bot that's on it, so it's plain which tab a bot is working in.
                            Text([URL(string: item.url)?.host() ?? item.url, botLine(item)].compactMap { $0 }.joined(separator: " · "))
                        }
                    }
                }
            } label: {
                Text("\(min(tabs.count, 99))")
                    .font(.system(size: scaled(12), weight: .bold)).monospacedDigit()
                    .frame(minWidth: 22, minHeight: 22)
                    .overlay(RoundedRectangle(cornerRadius: 5).stroke(Theme.primary, lineWidth: 1.6))
            }
            .menuOrder(.priority)
            .accessibilityLabel("Tabs")
        }
        .font(.system(size: scaled(17), weight: .medium))
        .padding(.horizontal, 16).padding(.vertical, 8)
        // The bar shows where the tab is. Editing starts empty, with that address faintly behind, so what's
        // typed replaces it; leaving puts it back.
        .onChange(of: current?.url) { _, url in if !editingAddress { address = url ?? "" } }
        .onChange(of: editingAddress) { _, editing in
            if editing { address = "" } else { newTab = false; address = current?.url ?? "" }
        }
    }

    private var current: BrowserTab? { tabs.first { $0.id == tab } }

    /// Who's on a tab: the bot by name when its session has said, "a bot" when the tool's mark is all there is.
    private func botLine(_ item: BrowserTab) -> String? {
        if let name = item.bot { return store.bots.first { $0.profile == name }?.name ?? name }
        return item.held == true ? "a bot" : nil
    }

    // MARK: Touches

    /// A finger on the trackpad moves the cursor this much faster than it moves itself.
    private static let speed: CGFloat = 1.6

    private func handle(_ touch: LiveSurface.Touch, in size: CGSize) {
        guard tab != nil, size.width > 0, size.height > 0 else { return }
        let fraction = { (point: CGPoint) in MacScreen.nearest(to: point, origin: .zero, shown: size) }
        switch touch {
        case .hover(let point):
            mouse = true
            cursor = fraction(point)
            return control.move(to: cursor)
        case .mouse(let point, let phase, let secondary, let clicks, let modifiers):
            mouse = true
            cursor = fraction(point)
            switch phase {
            case .began: control.down(at: cursor, secondary: secondary, clicks: clicks, modifiers: modifiers)
            case .changed: control.move(to: cursor)
            case .ended: control.up(at: cursor, clicks: clicks)
            }
            return
        case .wheel(let point, let delta, let ended, let modifiers):
            mouse = true
            cursor = fraction(point)
            return scroll(by: delta, at: cursor, in: size, ended: ended, modifiers: modifiers)
        default: mouse = false
        }
        switch touch {
        case .tap(let point):
            let at = trackpad ? cursor : fraction(point)
            // A second tap soon after, near the first, is a double-click, which selects a word.
            let double = Date.now.timeIntervalSince(lastTap.time) < 0.35
                && abs(at.x - lastTap.at.x) * size.width < 24 && abs(at.y - lastTap.at.y) * size.height < 24
            lastTap = double ? (.distantPast, .zero) : (.now, at)
            control.click(at: at, clicks: double ? 2 : 1)
        case .secondaryTap(let point):
            control.click(at: trackpad ? cursor : fraction(point), secondary: true)
        case .pan(let point, let delta, let fingers, let ended):
            if trackpad && fingers == 1 {
                moveCursor(by: delta, in: size)
                control.move(to: cursor)
            } else {
                scroll(by: delta, at: trackpad ? cursor : fraction(point), in: size, ended: ended)
            }
        case .hold(let point, let delta, let phase):
            if trackpad { moveCursor(by: delta, in: size) }
            let at = trackpad ? cursor : fraction(point)
            switch phase {
            case .began:
                Haptics.tap()
                control.down(at: at)
            case .changed: control.move(to: at)
            case .ended: control.up(at: at)
            }
        default: break
        }
    }

    private func moveCursor(by delta: CGSize, in size: CGSize) {
        cursor = CGPoint(x: min(1, max(0, cursor.x + delta.width * Self.speed / size.width)),
                         y: min(1, max(0, cursor.y + delta.height * Self.speed / size.height)))
    }

    /// Scrolls as the fingers or the wheel move, in page pixels.
    private func scroll(by delta: CGSize, at point: CGPoint, in size: CGSize, ended: Bool, modifiers: [String] = []) {
        let scale = pageSize.width > 0 ? pageSize.width / size.width : 1
        scrollDebt.width += delta.width * scale
        scrollDebt.height += delta.height * scale
        guard abs(scrollDebt.width) > 4 || abs(scrollDebt.height) > 4 || ended else { return }
        control.scroll(at: point, by: scrollDebt, modifiers: modifiers)
        scrollDebt = .zero
    }

    // MARK: The page

    /// Lays the page out at this view's size while it's open, so it reads like a phone page.
    private func fit(_ size: CGSize) {
        guard let tab, size.width >= 200, size.height >= 200 else { return }
        send(tab, ["kind": "fit", "width": Int(size.width), "height": Int(size.height)])
    }

    private func loadTabs() async {
        guard let api else { return errorText = "Pair Hermes first." }
        do {
            let state = try await api.browserState()
            tabs = state.tabs
            control.api = api
            control.level = state.input ?? 0
            control.say = { said in
                // With the trackpad, a tap clicks where the pointer is, not under the finger.
                show(trackpad && !mouse && said.hasPrefix("Tap a field") ? "Move the pointer onto a field and tap first" : said)
            }
            if tab == nil, let preferredTab, tabs.contains(where: { $0.id == preferredTab }) { tab = preferredTab }
            // A card named a tab that has closed: say so rather than opening some other page as if it were it.
            if tab == nil, let preferredTab, !tabs.contains(where: { $0.id == preferredTab }) {
                show("That page has closed. Showing another tab.")
            }
            if tab == nil, site == nil, preferredTab == nil, tabs.contains(where: { $0.id == lastWatched }) { tab = lastWatched }
            if tab == nil {
                let wanted = site.flatMap { URL(string: $0) }.map { ($0.scheme ?? "") + "://" + ($0.host() ?? "") }
                tab = tabs.first { item in
                    guard let wanted, let url = URL(string: item.url) else { return false }
                    return ((url.scheme ?? "") + "://" + (url.host() ?? "")).lowercased() == wanted.lowercased()
                }?.id ?? tabs.first?.id
            }
            if tabs.isEmpty { errorText = "No tabs are open. Open an address below." }
        } catch {
            errorText = AppStore.friendly(error)
        }
    }

    /// Lays the page out for this screen, then shows each new picture as it comes.
    private func stream() async {
        guard let api, let tab else { return }
        image = nil
        var seq = 0
        // The page's area is measured once the view is laid out, which can be just after this starts.
        for _ in 0..<30 where area.width == 0 { try? await Task.sleep(for: .milliseconds(100)) }
        fit(area)
        // The tabs are watched on their own beat: a picture can take five seconds to come on a still page, and
        // a pop-up waiting behind it was followed late.
        let watcher = Task { await watchTabs(api, from: tab) }
        defer { watcher.cancel() }
        while !Task.isCancelled {
            do {
                if let frame = try await api.browserFrame(tab: tab, after: seq) {
                    seq = frame.seq
                    pageSize = frame.size
                    if let picture = UIImage(data: frame.jpeg) { image = picture }
                    errorText = nil
                }
            } catch {
                if Task.isCancelled { return }
                errorText = AppStore.friendly(error)
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }

    /// A page that loads or navigates changes the tab's title and address, and a pop-up or a link that opens a
    /// new tab shows up here: follow it, and come back to its opener when it closes. Switching `tab` restarts
    /// the stream, and this with it.
    private func watchTabs(_ api: HermesAPI, from shown: String) async {
        // Tabs this page had opened before it was shown aren't followed. A new one is, whenever it's seen with
        // its opener: Chrome lists a new tab a moment before it says which tab opened it.
        let earlier = Set(tabs.filter { $0.opener == shown }.map(\.id))
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(1.5))
            guard !Task.isCancelled, let latest = try? await api.browserTabs(), !Task.isCancelled else { continue }
            tabs = latest
            if let opened = latest.last(where: { $0.opener == shown && !earlier.contains($0.id) }) {
                tab = opened.id
                return show("Opened in a new tab")
            }
            if !latest.contains(where: { $0.id == shown }), let next = following ?? latest.first?.id {
                tab = next
                return
            }
            following = latest.first { $0.id == shown }?.opener
        }
    }

    /// Escape in the browser's own window, for a prompt Chrome draws outside the page (a passkey's).
    private func closePrompt() {
        guard let tab else { return }
        Task {
            do {
                try await api?.browserInput(tab: tab, ["kind": "prompt"])
                show("Closed Chrome's prompt")
            } catch {
                show(AppStore.friendly(error))
            }
        }
    }

    private func show(_ text: String) {
        withAnimation { notice = text }
        Task {
            try? await Task.sleep(for: .seconds(1.6))
            withAnimation { if notice == text { notice = nil } }
        }
    }

    /// Back, forward or reload on the tab shown.
    private func navigate(_ kind: String) {
        guard let tab else { return }
        Task {
            do { try await api?.browserInput(tab: tab, ["kind": kind]) } catch { show(AppStore.friendly(error)) }
        }
    }

    /// The address bar: this tab goes there, or a new tab does after +. Words without a dot are a search.
    private func go() {
        var target = address.trimmingCharacters(in: .whitespaces)
        guard !target.isEmpty else { return }
        if !target.contains("."), !target.contains("://"), !target.hasPrefix("localhost") {
            target = "https://www.google.com/search?q=" + (target.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? target)
        }
        if newTab || tab == nil { return open(target) }
        let address = url(target)
        guard let tab else { return }
        Task {
            do { try await api?.browserInput(tab: tab, ["kind": "navigate", "url": address]) } catch { show(AppStore.friendly(error)) }
        }
    }

    private func closeTab() {
        guard let closing = tab, let api else { return }
        // Where to go next: the tab that opened it, else the one beside it.
        let index = tabs.firstIndex { $0.id == closing } ?? 0
        let rest = tabs.filter { $0.id != closing }
        let next = current?.opener.flatMap { opener in rest.first { $0.id == opener }?.id } ?? (rest.isEmpty ? nil : rest[min(index, rest.count - 1)].id)
        Task {
            do {
                try await api.browserInput(tab: closing, ["kind": "close"])
                tabs = rest
                tab = next
                if next == nil { errorText = "No tabs are open. Open an address below."; image = nil }
            } catch {
                show(AppStore.friendly(error))
            }
        }
    }

    /// A typed address as a web address: a local one over plain http, since it has no certificate, else https.
    private func url(_ typed: String) -> String {
        guard !typed.contains("://") else { return typed }
        let host = typed.split(separator: "/").first.map { String($0.split(separator: ":").first ?? "") } ?? ""
        let local = host == "localhost" || host.hasSuffix(".local") || host.allSatisfy { $0.isNumber || $0 == "." }
        return (local ? "http://" : "https://") + typed
    }

    private func open(_ typed: String) {
        let target = url(typed)
        guard let api else { return }
        editingAddress = false
        Task {
            do {
                let opened = try await api.browserOpen(target)
                tabs = try await api.browserTabs()
                tab = opened.id
            } catch {
                errorText = AppStore.friendly(error)
            }
        }
    }

    private func send(_ tab: String, _ fields: [String: any Sendable]) {
        Task { try? await api?.browserInput(tab: tab, fields) }
    }
}

/// Picks up the bot browser from the inbox or a chat: a button in the top bar while Bot browser is on. From a
/// chat it opens the tab that chat's bot last asked you about, when there is one.
struct BotBrowserButton: View {
    @Environment(AppStore.self) private var store
    @AppStorage(Integrations.botBrowser) private var on = false
    var site: String? = nil
    var tab: String? = nil
    @State private var open = false

    var body: some View {
        if on, !store.isDemo {
            GlassCircleButton(systemName: "globe", label: "Bot browser") {
                Haptics.tap()
                open = true
            }
            .fullScreenCover(isPresented: $open) {
                NavigationStack { BotBrowserView(site: site, preferredTab: tab) }.environment(store)
            }
        }
    }
}

/// Signs in on the tab's page with a login from the phone's own password manager: these fields are the kind
/// iOS fills from Passwords or 1Password. What's picked goes straight into the page, only while it's on the
/// tab's site, and no bot sees it.
private struct BrowserSignInSheet: View {
    let tab: BrowserTab
    /// Called once the page has the login, with what to tell the owner.
    let onDone: (String) -> Void
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var username = ""
    @State private var password = ""
    @State private var sending = false
    @State private var errorText: String?
    @FocusState private var focus: Bool

    private var site: String {
        guard let url = URL(string: tab.url), let scheme = url.scheme, let host = url.host() else { return tab.url }
        return url.port.map { "\(scheme)://\(host):\($0)" } ?? "\(scheme)://\(host)"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Sign in").font(.system(size: scaled(18), weight: .semibold))
                Spacer()
                // A sheet on a Mac can't be swiped away.
                if Device.isMac { GlassCircleButton(systemName: "xmark", label: "Close") { dismiss() } }
            }
            Label("Filled into \(URL(string: tab.url)?.host() ?? tab.url) only. No bot sees it.", systemImage: "lock.fill")
                .font(.system(size: scaled(13))).foregroundStyle(Theme.secondary)
            // Saved logins from the password manager on the computer, filled there. Below, the phone's own.
            SavedLoginRows(site: site, tab: tab.id, profile: tab.bot ?? store.pairedProfiles.first, onFilled: onDone)
            TextField("", text: $username, prompt: Text("Username or email").foregroundStyle(Theme.tertiary))
                .textContentType(.username).keyboardType(.emailAddress)
                .textInputAutocapitalization(.never).autocorrectionDisabled()
                .focused($focus)
                .padding(.horizontal, 14).padding(.vertical, 12)
                .background(Theme.fill, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            SecureField("", text: $password, prompt: Text("Password").foregroundStyle(Theme.tertiary))
                .textContentType(.password)
                .submitLabel(.go)
                .onSubmit { Task { await send() } }
                .padding(.horizontal, 14).padding(.vertical, 12)
                .background(Theme.fill, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            HStack {
                if let errorText { Text(errorText).font(.system(size: scaled(14))).foregroundStyle(Theme.danger) }
                Spacer()
                Button {
                    Task { await send() }
                } label: {
                    Group { if sending { ProgressView().tint(Theme.pillText) } else { Text("Sign in") } }
                        .font(.system(size: scaled(16), weight: .semibold))
                        .foregroundStyle(Theme.pillText)
                        .padding(.horizontal, 20).frame(minHeight: 44)
                        .background(Theme.pill, in: Capsule())
                }
                .disabled((username.isEmpty && password.isEmpty) || sending)
                .opacity(username.isEmpty && password.isEmpty ? 0.35 : 1)
            }
        }
        .font(.system(size: scaled(17)))
        .foregroundStyle(Theme.primary)
        .padding(20)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Theme.surface)
    }

    private func send() async {
        guard !(username.isEmpty && password.isEmpty), !sending, let api = store.bridgeAPI else { return }
        sending = true
        errorText = nil
        defer { sending = false }
        do {
            try await api.browserSignIn(site: site, tab: tab.id, username: username, password: password)
            password = ""
            onDone("Signed in from your passwords")
        } catch {
            errorText = AppStore.friendly(error)
        }
    }
}

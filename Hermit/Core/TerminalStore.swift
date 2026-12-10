import LocalAuthentication
import SwiftTerm
import UIKit

/// One session on the Mac, with the terminal that shows it. Kept while the sheet is closed, so opening it
/// again shows the same screen at once, and the Mac's copy carries on in the meantime.
@MainActor @Observable
final class TerminalTab: NSObject, Identifiable {
    let id: String
    let host: TerminalHost
    let view: TerminalView
    private(set) var title: String
    private(set) var ended = false
    /// Changes as output arrives, so the session's card redraws its preview.
    private(set) var version = 0
    /// Its herdr agents, for a connection to herdr on the Mac.
    var herdr: HerdrStatus?

    /// What it's attached to, for the card and the title bar: "tmux · main", "herdr · 2 working · 3 done".
    var muxLine: String {
        switch host.mux {
        case .none: return "No multiplexer"
        case .tmux: return "tmux · \(host.session)"
        case .herdr: return ["herdr", host.session.isEmpty ? nil : host.session, herdr?.line].compactMap { $0 }.joined(separator: " · ")
        }
    }
    @ObservationIgnored private var offset = 0
    @ObservationIgnored private weak var store: TerminalStore?
    @ObservationIgnored private var stream: Task<Void, Never>?
    @ObservationIgnored private var outbox: AsyncStream<Data>.Continuation?
    @ObservationIgnored private var sizeTask: Task<Void, Never>?

    init(info: TerminalSessionInfo, store: TerminalStore) {
        id = info.id
        host = info.host
        title = info.host.name
        ended = info.ended != nil
        self.store = store
        view = TerminalView(frame: CGRect(x: 0, y: 0, width: 390, height: 600),
                            font: UIFont.monospacedSystemFont(ofSize: 12, weight: .regular))
        super.init()
        view.terminalDelegate = self
        view.nativeBackgroundColor = Self.background
        view.nativeForegroundColor = UIColor(white: 0.92, alpha: 1)
        view.backgroundColor = Self.background
        view.keyboardAppearance = .dark
        // SwiftTerm 1.10.1 reports a tap as the middle button and a drag as middle-button motion, which herdr
        // and other full-screen programs ignore. Its own reporting is off, and these send a left click and
        // scroll-wheel steps instead, only while the program asks for the mouse.
        view.allowMouseReporting = false
        let tap = UITapGestureRecognizer(target: self, action: #selector(tapped(_:)))
        tap.delegate = self
        view.addGestureRecognizer(tap)
        let pan = UIPanGestureRecognizer(target: self, action: #selector(panned(_:)))
        pan.delegate = self
        view.addGestureRecognizer(pan)
        startSending()
    }

    @ObservationIgnored private var panRemainder: CGFloat = 0

    private var mouseOn: Bool { view.getTerminal().mouseMode != .off }

    /// The size of one character cell, worked out the way SwiftTerm does.
    private var cell: CGSize {
        let font = view.font
        return CGSize(width: max(1, ("W" as NSString).size(withAttributes: [.font: font]).width),
                      height: max(1, ceil(font.ascender - font.descender + font.leading)))
    }

    /// The cell under a point, counted from the top-left of what's on screen.
    private func cell(at point: CGPoint) -> (col: Int, row: Int) {
        let terminal = view.getTerminal()
        let size = cell
        let col = Int((point.x / size.width).rounded(.down))
        let row = Int(((point.y - view.contentOffset.y) / size.height).rounded(.down))
        return (min(max(0, col), terminal.cols - 1), min(max(0, row), terminal.rows - 1))
    }

    @objc private func tapped(_ gesture: UITapGestureRecognizer) {
        guard gesture.state == .ended, mouseOn, !ended else { return }
        let terminal = view.getTerminal()
        let at = cell(at: gesture.location(in: view))
        let press = terminal.encodeButton(button: 0, release: false, shift: false, meta: false, control: false)
        terminal.sendEvent(buttonFlags: press, x: at.col, y: at.row)
        if terminal.mouseMode != .x10 {
            let release = terminal.encodeButton(button: 0, release: true, shift: false, meta: false, control: false)
            terminal.sendEvent(buttonFlags: release, x: at.col, y: at.row)
        }
    }

    /// A swipe becomes the scroll wheel, a step for each line the finger moves.
    @objc private func panned(_ gesture: UIPanGestureRecognizer) {
        guard mouseOn, !ended else { return }
        switch gesture.state {
        case .began:
            panRemainder = 0
        case .changed:
            let terminal = view.getTerminal()
            panRemainder += gesture.translation(in: view).y
            gesture.setTranslation(.zero, in: view)
            let step = cell.height
            let at = cell(at: gesture.location(in: view))
            while abs(panRemainder) >= step {
                // Finger down shows earlier lines, as the wheel turned up does.
                let up = panRemainder > 0
                let flags = terminal.encodeButton(button: up ? 4 : 5, release: false, shift: false, meta: false, control: false)
                terminal.sendEvent(buttonFlags: flags, x: at.col, y: at.row)
                panRemainder += up ? -step : step
            }
        default:
            panRemainder = 0
        }
    }

    static let background = UIColor(red: 0.07, green: 0.07, blue: 0.09, alpha: 1)

    /// Follows the Mac's output from where this copy left off. A dropped connection, or the app coming back
    /// from the background, picks up from the same place.
    func attach() {
        guard stream == nil, !ended, let api = store?.api else { return }
        stream = Task { [weak self] in
            while let self, !Task.isCancelled, !self.ended {
                do {
                    for try await event in api.terminalStream(id: self.id, from: self.offset) {
                        switch event {
                        case .output(let at, let data):
                            // Bytes already shown, from a reconnect that overlapped, are skipped.
                            let skip = max(0, self.offset - at)
                            guard skip < data.count else { continue }
                            let fresh = data.dropFirst(skip)
                            self.view.feed(byteArray: ArraySlice([UInt8](fresh)))
                            self.offset = at + data.count
                            self.version &+= 1
                        case .ended:
                            self.finish()
                        }
                    }
                } catch {
                    if (error as? APIError)?.status == 404 { self.finish() }
                }
                try? await Task.sleep(for: .seconds(1))
            }
            self?.stream = nil
        }
    }

    func detach() {
        stream?.cancel()
        stream = nil
    }

    private func finish() {
        guard !ended else { return }
        ended = true
        view.feed(text: "\r\n\u{1b}[2m[Session ended]\u{1b}[0m\r\n")
        version &+= 1
    }

    /// Keystrokes go out one request at a time, in order. Ones typed while a request is out go together.
    private func startSending() {
        let (inputs, continuation) = AsyncStream<Data>.makeStream()
        outbox = continuation
        Task { [weak self] in
            var pending = Data()
            for await chunk in inputs {
                pending.append(chunk)
                guard let self, let api = self.store?.api else { pending.removeAll(); continue }
                let batch = pending
                pending.removeAll()
                try? await api.terminalInput(id: self.id, data: batch)
            }
        }
    }

    func send(_ bytes: [UInt8]) {
        guard !ended else { return }
        outbox?.yield(Data(bytes))
    }

    /// The last lines on screen, for the session's card.
    var preview: [String] {
        let terminal = view.getTerminal()
        let lines = (0..<terminal.rows).compactMap { terminal.getLine(row: $0)?.translateToString(trimRight: true) }
        var shown = Array(lines.reversed().drop(while: { $0.isEmpty }).reversed())
        if shown.count > 14 { shown = Array(shown.suffix(14)) }
        return shown
    }

    func close() {
        outbox?.finish()
        detach()
        guard let api = store?.api else { return }
        let id = id
        Task { try? await api.closeTerminal(id: id) }
    }
}

extension TerminalTab: UIGestureRecognizerDelegate {
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                           shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        // Only for a program that wants the mouse. Otherwise SwiftTerm's own scrolling and selection apply.
        MainActor.assumeIsolated { mouseOn }
    }
}

extension TerminalTab: @preconcurrency TerminalViewDelegate {
    func send(source: TerminalView, data: ArraySlice<UInt8>) { send(Array(data)) }

    func sizeChanged(source: TerminalView, newCols: Int, newRows: Int) {
        guard let api = store?.api, !ended else { return }
        let id = id
        sizeTask?.cancel()
        // Settles first: a sheet opening resizes it several times in a row.
        sizeTask = Task {
            try? await Task.sleep(for: .milliseconds(150))
            guard !Task.isCancelled else { return }
            try? await api.terminalResize(id: id, cols: newCols, rows: newRows)
        }
    }

    func setTerminalTitle(source: TerminalView, title: String) {
        let trimmed = title.trimmingCharacters(in: .whitespaces)
        self.title = trimmed.isEmpty ? host.name : trimmed
    }

    func hostCurrentDirectoryUpdate(source: TerminalView, directory: String?) {}
    func scrolled(source: TerminalView, position: Double) {}

    func requestOpenLink(source: TerminalView, link: String, params: [String: String]) {
        if let url = URL(string: link), ["http", "https"].contains(url.scheme?.lowercased()) { UIApplication.shared.open(url) }
    }

    func bell(source: TerminalView) { Haptics.tap() }

    func clipboardCopy(source: TerminalView, content: Data) {
        if let text = String(data: content, encoding: .utf8) { UIPasteboard.general.string = text }
    }

    func iTermContent(source: TerminalView, content: ArraySlice<UInt8>) {}
    func rangeChanged(source: TerminalView, startY: Int, endY: Int) {}
}

/// Saved connections and the sessions running on the Mac. One for the app, so sessions outlive the sheet.
@MainActor @Observable
final class TerminalStore {
    private(set) var hosts: [TerminalHost] = []
    private(set) var tabs: [TerminalTab] = []
    /// The session on screen, or nil for the list of sessions and connections.
    var active: String?
    var isPresented = false
    var errorText: String?
    /// With Ask for Face ID on, the terminal stays covered until Face ID passes, again after each time in the background.
    private(set) var locked = true

    static let faceIDKey = "terminal.faceID"
    var needsUnlock: Bool { UserDefaults.standard.bool(forKey: Self.faceIDKey) && locked }

    func unlock() async {
        let context = LAContext()
        let passed = (try? await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "Open the terminal")) ?? false
        if passed { locked = false }
    }
    static let shared = TerminalStore()

    private init() {
        // In the background iOS stops the streams anyway. Back in front, each picks up where it stopped.
        NotificationCenter.default.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated {
                TerminalStore.shared.detachAll()
                TerminalStore.shared.locked = true
            }
        }
        NotificationCenter.default.addObserver(forName: UIApplication.willEnterForegroundNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { TerminalStore.shared.attachAll() }
        }
    }

    var api: HermesAPI? { AppStore.shared.isDemo ? nil : AppStore.shared.bridgeAPI }

    /// The Terminal switch, under Integrations. The Mac enforces it too, and only a device key opens it.
    static var isAvailable: Bool {
        Integrations.isOn(Integrations.terminal, default: false) && AppStore.shared.hasDeviceKey
    }
    var running: Int { tabs.filter { !$0.ended }.count }
    var activeTab: TerminalTab? { tabs.first { $0.id == active } }

    /// Takes in sessions the Mac still has, including ones opened before the app last quit.
    func refresh() async {
        guard let api else { return }
        do {
            async let hostList = api.terminalHosts()
            async let sessionList = api.terminalSessions()
            hosts = try await hostList
            let sessions = try await sessionList
            let known = Set(tabs.map(\.id))
            for info in sessions where !known.contains(info.id) {
                let tab = TerminalTab(info: info, store: self)
                tabs.append(tab)
            }
            errorText = nil
        } catch {
            errorText = AppStore.friendly(error)
        }
        attachAll()
    }

    /// Reads how herdr's agents stand, for each session attached to herdr on the Mac.
    func refreshHerdr() async {
        guard let api else { return }
        for tab in tabs where tab.host.mux == .herdr && tab.host.kind == .local && !tab.ended {
            if let status = try? await api.herdrStatus(session: tab.id), status != tab.herdr { tab.herdr = status }
        }
    }

    func attachAll() {
        for tab in tabs { tab.attach() }
    }

    func detachAll() {
        for tab in tabs { tab.detach() }
    }

    func open(_ host: TerminalHost) async {
        guard let api else { return }
        do {
            let info = try await api.openTerminal(host: host.id, cols: 80, rows: 30)
            let tab = TerminalTab(info: info, store: self)
            tabs.append(tab)
            tab.attach()
            active = tab.id
            errorText = nil
        } catch {
            errorText = AppStore.friendly(error)
        }
    }

    /// Pastes a picture into a session, through the Mac's clipboard. Large photos are made smaller first.
    func paste(_ image: UIImage, into tab: TerminalTab) async {
        guard let api else { return }
        let png = await Task.detached(priority: .userInitiated) { () -> Data? in
            let longest = max(image.size.width, image.size.height)
            let scale = min(1, 2000 / max(longest, 1))
            let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            return UIGraphicsImageRenderer(size: size, format: format).image { _ in
                image.draw(in: CGRect(origin: .zero, size: size))
            }.pngData()
        }.value
        guard let png else { return }
        do {
            try await api.pasteTerminalImage(id: tab.id, png: png)
            Haptics.success()
            errorText = nil
        } catch {
            errorText = AppStore.friendly(error)
        }
    }

    func close(_ tab: TerminalTab) {
        tab.close()
        tabs.removeAll { $0.id == tab.id }
        if active == tab.id { active = nil }
    }

    func save(_ host: TerminalHost) async throws {
        guard let api else { return }
        let saved = try await api.saveTerminalHost(host)
        hosts.removeAll { $0.id == saved.id }
        hosts.append(saved)
    }

    func delete(_ host: TerminalHost) async {
        guard let api else { return }
        hosts.removeAll { $0.id == host.id }
        try? await api.deleteTerminalHost(id: host.id)
    }
}

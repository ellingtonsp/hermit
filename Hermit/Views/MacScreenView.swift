import SwiftUI
import UIKit

/// The computer's own screen, live: what a bot using the computer is doing, or the desktop itself when you
/// need it. A mouse and a keyboard work as if they were plugged into it. A finger moves the pointer, a tap clicks
/// under it, two fingers scroll, and touching and holding then moving drags. In Touch, a tap clicks where you
/// tap instead. See docs/MAC-SCREEN.md.
struct MacScreenView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.verticalSizeClass) private var height
    @AppStorage("macScreen.touch") private var touch = false
    @State private var control = LiveControl(.screen)
    @State private var image: UIImage?
    @State private var errorText: String?
    @State private var zoom: CGFloat = 1
    /// The pointer, as fractions of the screen.
    @State private var cursor = CGPoint(x: 0.5, y: 0.5)
    /// Where a mouse is in the view, while there's one.
    @State private var mouse: CGPoint?
    @State private var scrollDebt: CGSize = .zero
    @State private var lastTap: (time: Date, at: CGPoint) = (.distantPast, .zero)
    @State private var notice: String?

    private var api: HermesAPI? { store.bridgeAPI }
    private var name: String { Host.isMac ? "Mac" : "Computer" }
    /// An iPhone on its side, where the picture gets the height and the buttons go beside it.
    private var sideways: Bool { height == .compact }

    var body: some View {
        VStack(spacing: 0) {
            if !sideways {
                HStack(spacing: 12) {
                    close
                    Text(name).font(.system(size: scaled(16), weight: .semibold)).lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    shrink
                    closer
                    if !Device.isMac {
                        Picker("Pointer", selection: $touch) {
                            Image(systemName: "rectangle.and.hand.point.up.left").tag(false).accessibilityLabel("Trackpad")
                            Image(systemName: "hand.tap").tag(true).accessibilityLabel("Touch")
                        }
                        .pickerStyle(.segmented)
                        .frame(width: 104)
                    }
                }
                .padding(.horizontal, 16).padding(.vertical, 10)
            }
            HStack(spacing: 0) {
                picture
                if sideways {
                    VStack(spacing: 8) {
                        close
                        GlassCircleButton(systemName: control.typing ? "keyboard.chevron.compact.down" : "keyboard",
                                          label: control.typing ? "Hide the keyboard" : "Keyboard") { control.typing.toggle() }
                        if !control.typing {
                            closer
                            GlassCircleButton(systemName: touch ? "hand.tap" : "rectangle.and.hand.point.up.left",
                                              label: touch ? "Use as a trackpad" : "Click where you tap") { touch.toggle() }
                            shrink
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 8).padding(.top, 10)
                }
            }
            if !sideways || control.typing { LiveKeyBar(control: control) { shortcuts } }
        }
        .foregroundStyle(Theme.primary)
        .background(Theme.surface)
        .toolbar(.hidden, for: .navigationBar)
        .liveNotice(notice, top: sideways ? 14 : 70)
        .task(id: errorText == nil) { await stream() }
        // One picture at a time: the small one steps aside for this.
        .onAppear { BrowserPiP.shared.fullViewOpened() }
        .onDisappear {
            control.up(at: cursor)
            BrowserPiP.shared.fullViewClosed()
        }
        .rotates()
    }

    private var close: some View {
        GlassCircleButton(systemName: "xmark", label: "Close the screen") { dismiss() }
    }

    @ViewBuilder private var shrink: some View {
        if image != nil {
            GlassCircleButton(systemName: "pip.enter", label: "Shrink to a small picture") {
                Haptics.tap()
                BrowserPiP.shared.show(tab: BrowserTile.macScreen)
                dismiss()
            }
        }
    }

    /// "2", or "2.4" from a pinch.
    private var zoomed: String { String(format: "%g", (Double(zoom) * 10).rounded() / 10) }

    private var closer: some View {
        Button {
            Haptics.tap()
            withAnimation(.snappy) { zoom = MacScreen.next(after: zoom) }
        } label: {
            Text("\(zoomed)×")
                .font(.system(size: scaled(15), weight: .semibold)).monospacedDigit()
                .frame(width: 46, height: 46)
                .background(Theme.fill, in: Circle())
        }
        .accessibilityLabel("Zoom")
        .accessibilityValue("\(zoomed) times")
    }

    private var picture: some View {
        GeometryReader { geometry in
            ZStack(alignment: .topLeading) {
                Color.black
                if let image {
                    // Sideways with the keyboard up there's little height left, so the picture keeps its width and
                    // slides with the pointer.
                    let room = sideways && control.typing ? CGSize(width: geometry.size.width, height: 10_000) : geometry.size
                    let shown = MacScreen.shown(picture: image.size, in: room, zoom: zoom)
                    let origin = mouse.map { MacScreen.origin(under: $0, shown: shown, in: geometry.size) }
                        ?? MacScreen.origin(cursor: cursor, shown: shown, in: geometry.size)
                    Image(uiImage: image).resizable().interpolation(.medium)
                        .frame(width: shown.width, height: shown.height)
                        .offset(x: origin.x, y: origin.y)
                        .accessibilityLabel("The \(name)'s screen")
                    // A real pointer is its own.
                    if mouse == nil, !Device.isMac {
                        Circle().fill(.white).frame(width: 14, height: 14)
                            .overlay(Circle().stroke(.black, lineWidth: 2))
                            .shadow(radius: 2)
                            .offset(x: origin.x + cursor.x * shown.width - 7, y: origin.y + cursor.y * shown.height - 7)
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                    }
                    // The whole area takes touches, so the pointer can be moved from below a short picture.
                    LiveSurface(control: control) { handle($0, shown: shown, view: geometry.size, points: image.size) }
                } else if let errorText {
                    VStack(spacing: 14) {
                        Text(errorText).font(.system(size: scaled(15))).foregroundStyle(.white.opacity(0.8))
                            .multilineTextAlignment(.center)
                        Button("Try again") { self.errorText = nil }
                            .font(.system(size: scaled(15), weight: .semibold))
                            .foregroundStyle(.white)
                    }
                    .padding(24)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ProgressView().tint(.white).frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height, alignment: .topLeading)
            .clipped()
        }
    }

    /// The ones a Mac or an iPad keeps for itself, and a phone has no keys for.
    private var shortcuts: some View {
        Menu {
            Button("Spotlight (⌘ Space)") { control.press(.key("Space", ["command"])) }
            Button("Switch app (⌘ Tab)") { control.press(.key("Tab", ["command"])) }
            Button("Select all (⌘ A)") { control.press(.key("a", ["command"])) }
            Button("Undo (⌘ Z)") { control.press(.key("z", ["command"])) }
            Button("Close window (⌘ W)") { control.press(.key("w", ["command"])) }
            Button("Quit app (⌘ Q)") { control.press(.key("q", ["command"])) }
        } label: { LiveKeyCap { Image(systemName: "ellipsis") } }
        .accessibilityLabel("More keys")
    }

    // MARK: Hands

    private func handle(_ touched: LiveSurface.Touch, shown: CGSize, view: CGSize, points: CGSize) {
        guard shown.width > 0 else { return }
        // As far on the screen as it moved here.
        let pace = points.width / shown.width
        switch touched {
        case .hover(let point):
            mouse = point
            cursor = under(point, shown, view)
            control.move(to: cursor)
        case .mouse(let point, let phase, let secondary, let clicks, let modifiers):
            mouse = point
            cursor = under(point, shown, view)
            switch phase {
            case .began: control.down(at: cursor, secondary: secondary, clicks: clicks, modifiers: modifiers)
            case .changed: control.move(to: cursor)
            case .ended: control.up(at: cursor, clicks: clicks)
            }
        case .wheel(let point, let delta, let ended, let modifiers):
            mouse = point
            cursor = under(point, shown, view)
            scroll(CGSize(width: delta.width * pace, height: delta.height * pace), ended: ended, modifiers: modifiers)
        case .pinch(_, let scale):
            zoom = min(MacScreen.closest, max(1, zoom * scale))
        default:
            finger(touched, shown: shown, view: view, pace: pace)
        }
    }

    private func under(_ point: CGPoint, _ shown: CGSize, _ view: CGSize) -> CGPoint {
        MacScreen.nearest(to: point, origin: MacScreen.origin(under: point, shown: shown, in: view), shown: shown)
    }

    private func finger(_ touched: LiveSurface.Touch, shown: CGSize, view: CGSize, pace: CGFloat) {
        // Where the picture was drawn when it was touched.
        let origin = mouse.map { MacScreen.origin(under: $0, shown: shown, in: view) } ?? MacScreen.origin(cursor: cursor, shown: shown, in: view)
        mouse = nil
        // In Touch, the place touched is the place meant, and the pointer goes there.
        let at = { (point: CGPoint) -> CGPoint? in
            guard touch else { return cursor }
            guard let spot = MacScreen.fraction(of: point, origin: origin, shown: shown) else { return nil }
            cursor = spot
            return spot
        }
        switch touched {
        case .tap(let point):
            guard let spot = at(point) else { return }
            let double = Date.now.timeIntervalSince(lastTap.time) < 0.35
                && abs(spot.x - lastTap.at.x) * shown.width < 24 && abs(spot.y - lastTap.at.y) * shown.height < 24
            lastTap = double ? (.distantPast, .zero) : (.now, spot)
            control.click(at: spot, clicks: double ? 2 : 1)
        case .secondaryTap(let point):
            guard let spot = at(point) else { return }
            control.click(at: spot, secondary: true)
        case .pan(_, let delta, let fingers, let ended):
            if !touch && fingers == 1 {
                cursor = MacScreen.moved(cursor, by: delta, shown: shown, zoom: zoom)
                control.move(to: cursor)
            } else {
                scroll(CGSize(width: delta.width * pace, height: delta.height * pace), ended: ended, modifiers: [])
            }
        case .hold(let point, let delta, let phase):
            if touch {
                cursor = MacScreen.nearest(to: point, origin: origin, shown: shown)
            } else {
                cursor = MacScreen.moved(cursor, by: delta, shown: shown, zoom: zoom)
            }
            switch phase {
            case .began:
                Haptics.tap()
                control.down(at: cursor)
            case .changed: control.move(to: cursor)
            case .ended: control.up(at: cursor)
            }
        default: break
        }
    }

    /// Whole steps only: the computer takes no part of a point, and a slow scroll is made of them.
    private func scroll(_ delta: CGSize, ended: Bool, modifiers: [String]) {
        scrollDebt.width += delta.width
        scrollDebt.height += delta.height
        let step = CGSize(width: scrollDebt.width.rounded(.towardZero), height: scrollDebt.height.rounded(.towardZero))
        control.scroll(at: cursor, by: step, modifiers: modifiers)
        scrollDebt = ended ? .zero : CGSize(width: scrollDebt.width - step.width, height: scrollDebt.height - step.height)
    }

    // MARK: The screen

    private func stream() async {
        guard errorText == nil else { return }
        guard let api else { return errorText = "Pair Hermes first." }
        control.api = api
        control.say = { show($0) }
        if let state = try? await api.screenState() {
            control.level = state.input ?? 0
            control.watchOnly = state.boot != nil && state.boot == LiveControl.boot
        }
        var seq = 0
        while !Task.isCancelled {
            do {
                if let frame = try await api.screenFrame(after: seq, size: 1920) {
                    seq = frame.seq
                    if let picture = UIImage(data: frame.jpeg) { image = picture }
                }
            } catch {
                if Task.isCancelled { return }
                // A picture that has stopped would pass for a live one, so it goes and the reason shows.
                image = nil
                errorText = AppStore.friendly(error)
                return
            }
        }
    }

    private func show(_ text: String) {
        withAnimation { notice = text }
        Task {
            try? await Task.sleep(for: .seconds(2.4))
            withAnimation { if notice == text { notice = nil } }
        }
    }
}

/// Opens the computer's screen from the inbox: a button in the top bar while Computer screen is on.
struct MacScreenButton: View {
    @Environment(AppStore.self) private var store
    @AppStorage(Integrations.macScreen) private var on = false
    @State private var open = false

    var body: some View {
        if on, !store.isDemo {
            GlassCircleButton(systemName: "display", label: "The \(Host.name)'s screen") {
                Haptics.tap()
                open = true
            }
            .fullScreenCover(isPresented: $open) {
                NavigationStack { MacScreenView() }.environment(store)
            }
        }
    }
}

/// What the computer still has to allow before its screen shows, and when the small picture comes up.
struct MacScreenSettingsView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @AppStorage(BrowserPiP.screenAutoKey) private var auto = true
    @State private var state: ScreenState?
    @State private var errorText: String?
    @State private var asking = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                GlassCircleButton(systemName: "chevron.left", label: "Back") { dismiss() }
                SettingsCard {
                    if let state, state.supported {
                        SettingsRow(title: "Screen Recording", subtitle: "Lets the \(Host.name) send pictures of its screen",
                                    value: state.capture ? "Allowed" : state.restart == true ? "Starting" : "Not yet", showsChevron: false)
                        CardDivider()
                        SettingsRow(title: "Accessibility", subtitle: "Lets taps and typing from here reach the \(Host.name)",
                                    value: state.control ? "Allowed" : "Not yet", showsChevron: false)
                        if !(state.capture && state.control) {
                            CardDivider()
                            Button {
                                Task { await ask() }
                            } label: {
                                SettingsRow(title: "Ask on the \(Host.name)", subtitle: "It asks on its own screen, where only you can say yes",
                                            value: asking ? "Asking" : nil, showsChevron: false)
                            }
                            .buttonStyle(.plain)
                            .disabled(asking)
                        }
                    } else if state != nil {
                        SettingsRow(title: "Not on this computer", subtitle: "Only a Mac can show its screen here", showsChevron: false)
                    } else {
                        SettingsRow(title: errorText ?? "Checking", subtitle: nil, showsChevron: false)
                    }
                }
                if let state, state.supported, !(state.capture && state.control) {
                    Text("On the \(Host.name), open System Settings, Privacy & Security, and turn on the program that runs Hermit's bridge (it shows as python) under Screen & System Audio Recording and under Accessibility. This page follows along as you do.")
                        .font(.system(size: scaled(13))).foregroundStyle(Theme.secondary)
                }
                SettingsCard {
                    NavigationLink { MacScreenView() } label: {
                        SettingsRow(title: "Open the screen", subtitle: "Watch and use it")
                    }
                    .buttonStyle(.plain)
                    CardDivider()
                    ToggleRow(title: "Show the screen as a bot uses the \(Host.name)", subtitle: "A small live picture in a corner of the chat",
                              isOn: $auto)
                }
            }
            .padding(16)
        }
        .foregroundStyle(Theme.primary)
        .background(Theme.surface)
        .toolbar(.hidden, for: .navigationBar)
        .task { await follow() }
    }

    /// Reads what the computer allows until both are, since the yes is given over there and the bridge
    /// restarts to pick up Screen Recording. A read that fails while it's away is tried again.
    private func follow() async {
        while !Task.isCancelled {
            do {
                state = try await store.bridgeAPI?.screenState()
                errorText = nil
            } catch {
                if state == nil { errorText = AppStore.friendly(error) }
            }
            if let state, state.ready || !state.supported { return }
            try? await Task.sleep(for: .seconds(2))
        }
    }

    private func ask() async {
        asking = true
        defer { asking = false }
        do { state = try await store.bridgeAPI?.screenAsk() } catch { errorText = AppStore.friendly(error) }
    }
}

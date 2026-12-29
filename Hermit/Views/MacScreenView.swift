import SwiftUI
import UIKit

/// The computer's own screen, live: what a bot using the computer is doing, or the desktop itself when you
/// need it. A finger moves the pointer, a tap clicks under it, two fingers scroll, and touching and holding
/// then moving drags. In Touch, a tap clicks where you tap instead. See docs/MAC-SCREEN.md.
struct MacScreenView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @AppStorage("macScreen.touch") private var touch = false
    @State private var image: UIImage?
    @State private var errorText: String?
    @State private var text = ""
    @State private var zoom: CGFloat = 1
    /// The pointer, as fractions of the screen.
    @State private var cursor = CGPoint(x: 0.5, y: 0.5)
    @State private var stroke: [CGPoint] = []
    @State private var scrollDebt: CGFloat = 0
    @State private var lastMove = Date.distantPast
    @State private var lastTap: (time: Date, at: CGPoint) = (.distantPast, .zero)
    @State private var notice: String?

    private var api: HermesAPI? { store.bridgeAPI }
    private var name: String { Host.isMac ? "Mac" : "Computer" }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                GlassCircleButton(systemName: "xmark", label: "Close the screen") { dismiss() }
                Text(name).font(.system(size: scaled(16), weight: .semibold)).lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if image != nil {
                    GlassCircleButton(systemName: "pip.enter", label: "Shrink to a small picture") {
                        Haptics.tap()
                        BrowserPiP.shared.show(tab: BrowserTile.macScreen)
                        dismiss()
                    }
                }
                Button {
                    Haptics.tap()
                    let next = (MacScreen.zooms.firstIndex(of: zoom) ?? 0) + 1
                    withAnimation(.snappy) { zoom = MacScreen.zooms[next % MacScreen.zooms.count] }
                } label: {
                    Text("\(Int(zoom))×").font(.system(size: scaled(15), weight: .semibold)).monospacedDigit()
                        .frame(width: 44, height: 44)
                        .background(Theme.fill, in: Circle())
                }
                .accessibilityLabel("Zoom")
                .accessibilityValue("\(Int(zoom)) times")
                Picker("Pointer", selection: $touch) {
                    Image(systemName: "rectangle.and.hand.point.up.left").tag(false).accessibilityLabel("Trackpad")
                    Image(systemName: "hand.tap").tag(true).accessibilityLabel("Touch")
                }
                .pickerStyle(.segmented)
                .frame(width: 104)
            }
            .padding(.horizontal, 16).padding(.vertical, 10)

            GeometryReader { geometry in
                ZStack(alignment: .topLeading) {
                    Color.black
                    if let image {
                        let shown = MacScreen.shown(picture: image.size, in: geometry.size, zoom: zoom)
                        let origin = MacScreen.origin(cursor: cursor, shown: shown, in: geometry.size)
                        Image(uiImage: image).resizable().interpolation(.medium)
                            .frame(width: shown.width, height: shown.height)
                            .offset(x: origin.x, y: origin.y)
                            .accessibilityLabel("The \(name)'s screen")
                        Circle().fill(.white).frame(width: 14, height: 14)
                            .overlay(Circle().stroke(.black, lineWidth: 2))
                            .shadow(radius: 2)
                            .offset(x: origin.x + cursor.x * shown.width - 7, y: origin.y + cursor.y * shown.height - 7)
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                        // The whole area takes touches, so the pointer can be moved from below a short picture.
                        TouchSurface { handle($0, shown: shown, origin: origin) }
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
                .clipped()
            }

            HStack(spacing: 10) {
                TextField("Type on the \(name)", text: $text)
                    .font(.system(size: scaled(16)))
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                    .submitLabel(.send)
                    .onSubmit { typeText() }
                PasteButton(payloadType: String.self) { strings in
                    Task { @MainActor in send(["kind": "text", "text": strings.joined(separator: "\n")]) }
                }
                .labelStyle(.iconOnly)
                .buttonBorderShape(.capsule)
                .controlSize(.small)
                .tint(Theme.fill)
                Menu {
                    Button("Escape") { key("Escape") }
                    Button("Tab") { key("Tab") }
                    Button("Space") { key("Space") }
                    Section("Arrows") {
                        Button("Up", systemImage: "arrow.up") { key("Up") }
                        Button("Down", systemImage: "arrow.down") { key("Down") }
                        Button("Left", systemImage: "arrow.left") { key("Left") }
                        Button("Right", systemImage: "arrow.right") { key("Right") }
                    }
                    Section("Command") {
                        Button("Spotlight (⌘ Space)") { key("Space", ["command"]) }
                        Button("Switch app (⌘ Tab)") { key("Tab", ["command"]) }
                        Button("Copy (⌘ C)") { key("c", ["command"]) }
                        Button("Paste (⌘ V)") { key("v", ["command"]) }
                        Button("Select all (⌘ A)") { key("a", ["command"]) }
                        Button("Undo (⌘ Z)") { key("z", ["command"]) }
                        Button("Close window (⌘ W)") { key("w", ["command"]) }
                    }
                } label: { Image(systemName: "command") }
                .accessibilityLabel("Keys")
                Button { key("Backspace") } label: { Image(systemName: "delete.left") }
                    .accessibilityLabel("Delete")
                Button { if text.isEmpty { key("Enter") } else { typeText(thenEnter: true) } } label: { Image(systemName: "return") }
                    .accessibilityLabel("Return")
            }
            .font(.system(size: scaled(18)))
            .padding(.horizontal, 16).padding(.vertical, 12)
            .background(Theme.surfaceRaised)
        }
        .foregroundStyle(Theme.primary)
        .background(Theme.surface)
        .toolbar(.hidden, for: .navigationBar)
        .overlay(alignment: .top) {
            if let notice {
                Text(notice).font(.system(size: scaled(14), weight: .medium))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16).padding(.vertical, 9)
                    .background(.black.opacity(0.82), in: Capsule())
                    .padding(.top, 70)
                    .transition(.opacity)
            }
        }
        .task(id: errorText == nil) { await stream() }
        // One picture at a time: the small one steps aside for this.
        .onAppear { BrowserPiP.shared.fullViewOpened() }
        .onDisappear { BrowserPiP.shared.fullViewClosed() }
    }

    // MARK: Touches

    private func handle(_ touched: TouchSurface.Touch, shown: CGSize, origin: CGPoint) {
        guard shown.width > 0 else { return }
        // In Touch, the place touched is the place meant, and the pointer goes there.
        let at = { (point: CGPoint) -> CGPoint? in
            guard touch else { return cursor }
            guard let spot = MacScreen.fraction(of: point, origin: origin, shown: shown) else { return nil }
            cursor = spot
            return spot
        }
        if case .pan = touched {
            UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        }
        switch touched {
        case .tap(let point):
            guard let spot = at(point) else { return }
            let double = Date.now.timeIntervalSince(lastTap.time) < 0.35
                && abs(spot.x - lastTap.at.x) * shown.width < 24 && abs(spot.y - lastTap.at.y) * shown.height < 24
            lastTap = double ? (.distantPast, .zero) : (.now, spot)
            send(["kind": "tap", "x": Double(spot.x), "y": Double(spot.y), "clicks": double ? 2 : 1])
        case .secondaryTap(let point):
            guard let spot = at(point) else { return }
            send(["kind": "rightclick", "x": Double(spot.x), "y": Double(spot.y)])
        case .pan(_, let delta, let fingers, let ended):
            if !touch && fingers == 1 {
                cursor = MacScreen.moved(cursor, by: delta, shown: shown, zoom: zoom)
                if ended || Date.now.timeIntervalSince(lastMove) > 0.06 {
                    lastMove = .now
                    send(["kind": "move", "x": Double(cursor.x), "y": Double(cursor.y)])
                }
            } else {
                // The content goes with the fingers, a step at a time so requests don't pile up.
                scrollDebt -= delta.height * 2
                guard abs(scrollDebt) > 16 || (ended && scrollDebt != 0) else { return }
                send(["kind": "scroll", "x": Double(cursor.x), "y": Double(cursor.y), "dx": 0, "dy": Double(scrollDebt)])
                scrollDebt = 0
            }
        case .hold(let point, let delta, let phase):
            if !touch { cursor = MacScreen.moved(cursor, by: delta, shown: shown, zoom: zoom) }
            guard let spot = at(point) else { return }
            switch phase {
            case .began: stroke = [spot]
            case .changed: stroke.append(spot)
            case .ended:
                stroke.append(spot)
                if stroke.count > 1 {
                    send(["kind": "drag", "points": stroke.map { [Double($0.x), Double($0.y)] }])
                } else {
                    send(["kind": "tap", "x": Double(spot.x), "y": Double(spot.y)])
                }
                stroke = []
            }
        }
    }

    // MARK: The screen

    private func stream() async {
        guard errorText == nil else { return }
        guard let api else { return errorText = "Pair Hermes first." }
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

    private func typeText(thenEnter: Bool = false) {
        guard !text.isEmpty else { return }
        let typed = text
        text = ""
        Task {
            do {
                try await api?.screenInput(["kind": "text", "text": typed])
                if thenEnter { try await api?.screenInput(["kind": "key", "key": "Enter"]) }
            } catch {
                text = typed
                show(AppStore.friendly(error))
            }
        }
    }

    private func key(_ name: String, _ modifiers: [String] = []) {
        send(["kind": "key", "key": name, "modifiers": modifiers])
    }

    private func send(_ fields: [String: any Sendable]) {
        Task {
            do { try await api?.screenInput(fields) } catch { show(AppStore.friendly(error)) }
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

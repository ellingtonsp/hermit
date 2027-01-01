import SwiftUI
import UIKit

/// The Android phone on the computer, live and in your hands: a tap taps, a finger swipes, and holding holds.
/// A mouse is a finger that also scrolls, and a keyboard types straight into it.
/// Opening it turns the phone on. See docs/ANDROID-PHONE.md.
struct AndroidPhoneView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.verticalSizeClass) private var height
    @State private var image: UIImage?
    @State private var errorText: String?
    @State private var control = LiveControl(.phone)
    /// Scrolling so far, sent as one swipe when it pauses.
    @State private var wheel: (at: CGPoint, by: CGSize)?
    @State private var wheelEnd: Task<Void, Never>?
    @State private var path: (from: CGPoint, to: CGPoint, began: Date)?
    @State private var notice: String?

    private var api: HermesAPI? { store.bridgeAPI }

    private var sideways: Bool { height == .compact }

    var body: some View {
        VStack(spacing: 0) {
            if !sideways {
                HStack(spacing: 12) {
                    close
                    Text("Android phone").font(.system(size: scaled(16), weight: .semibold)).lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    shrink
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
                            GlassCircleButton(systemName: "chevron.backward", label: "Back") { key("back") }
                            GlassCircleButton(systemName: "circle", label: "Home") { key("home") }
                            GlassCircleButton(systemName: "square.on.square", label: "Recent apps") { key("recents") }
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 8).padding(.top, 10)
                }
            }
            if !sideways {
                HStack(spacing: 0) {
                    button("Back", "chevron.backward") { key("back") }
                    button("Home", "circle") { key("home") }
                    button("Recent apps", "square.on.square") { key("recents") }
                }
                .padding(.top, 6)
                .background(Theme.surfaceRaised)
            }
            // On a Mac every key it has is on the keyboard.
            if !Device.isMac, !sideways || control.typing { LiveKeyBar(control: control) { EmptyView() } }
        }
        .foregroundStyle(Theme.primary)
        .background(Theme.surface)
        .toolbar(.hidden, for: .navigationBar)
        .liveNotice(notice, top: sideways ? 14 : 70)
        .task(id: errorText == nil) { await stream() }
        // One picture at a time: the small one steps aside for this.
        .onAppear { BrowserPiP.shared.fullViewOpened() }
        .onDisappear { BrowserPiP.shared.fullViewClosed() }
        .rotates()
    }

    private var close: some View {
        GlassCircleButton(systemName: "xmark", label: "Close the phone") { dismiss() }
    }

    @ViewBuilder private var shrink: some View {
        if image != nil {
            GlassCircleButton(systemName: "pip.enter", label: "Shrink to a small picture") {
                Haptics.tap()
                BrowserPiP.shared.show(tab: BrowserTile.androidPhone)
                dismiss()
            }
        }
    }

    private var picture: some View {
        GeometryReader { geometry in
            ZStack {
                Color.black
                if let image {
                    let shown = BrowserTile.fitted(image.size, in: geometry.size)
                    Image(uiImage: image).resizable().interpolation(.medium)
                        .frame(width: shown.width, height: shown.height)
                        .accessibilityLabel("The Android phone's screen")
                        .overlay { LiveSurface(control: control) { handle($0, shown: shown) } }
                } else if let errorText {
                    VStack(spacing: 14) {
                        Text(errorText).font(.system(size: scaled(15))).foregroundStyle(.white.opacity(0.8))
                            .multilineTextAlignment(.center)
                        Button("Try again") { self.errorText = nil }
                            .font(.system(size: scaled(15), weight: .semibold)).foregroundStyle(.white)
                    }
                    .padding(24)
                } else {
                    VStack(spacing: 14) {
                        ProgressView().tint(.white)
                        Text("Turning the phone on. This can take a minute.")
                            .font(.system(size: scaled(15))).foregroundStyle(.white.opacity(0.8))
                    }
                    .padding(24)
                }
            }
        }
    }

    private func button(_ label: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button { Haptics.tap(); action() } label: {
            Image(systemName: symbol).font(.system(size: scaled(17), weight: .medium)).frame(maxWidth: .infinity, minHeight: 40)
                .contentShape(Rectangle())
        }
        .accessibilityLabel(label)
    }

    private func handle(_ touched: LiveSurface.Touch, shown: CGSize) {
        func at(_ point: CGPoint) -> CGPoint {
            CGPoint(x: min(1, max(0, point.x / shown.width)), y: min(1, max(0, point.y / shown.height)))
        }
        guard shown.width > 0, shown.height > 0 else { return }
        switch touched {
        case .tap(let point), .secondaryTap(let point):
            send(["kind": "tap", "x": Double(at(point).x), "y": Double(at(point).y)])
        case .pan(let point, let delta, _, let ended):
            let from = path?.from ?? at(CGPoint(x: point.x - delta.width, y: point.y - delta.height))
            path = (from, at(point), path?.began ?? .now)
            if ended { finish() }
        case .hold(let point, _, let phase):
            switch phase {
            case .began: path = (at(point), at(point), .now)
            case .changed: path?.to = at(point)
            case .ended:
                // Held and let go in place is a long press. Held and moved is a slow drag.
                if let path, AndroidSwipe(from: path.from, to: path.to, seconds: 1).fields == nil {
                    self.path = nil
                    send(["kind": "hold", "x": Double(path.from.x), "y": Double(path.from.y)])
                } else {
                    finish()
                }
            }
        case .mouse(let point, let phase, _, _, _):
            switch phase {
            case .began: path = (at(point), at(point), .now)
            case .changed: path?.to = at(point)
            case .ended:
                guard let done = path else { return }
                path?.to = at(point)
                let seconds = Date.now.timeIntervalSince(done.began)
                if AndroidSwipe(from: done.from, to: at(point), seconds: seconds).fields != nil { return finish() }
                path = nil
                send(["kind": seconds > 0.45 ? "hold" : "tap", "x": Double(done.from.x), "y": Double(done.from.y)])
            }
        case .wheel(let point, let delta, _, _):
            var going = wheel ?? (at(point), .zero)
            going.by.width += delta.width / shown.width
            going.by.height += delta.height / shown.height
            wheel = going
            wheelEnd?.cancel()
            // The phone takes whole swipes, so scrolling goes as one each time it pauses or has gone far.
            if hypot(going.by.width, going.by.height) > 0.3 { return scroll() }
            wheelEnd = Task {
                try? await Task.sleep(for: .milliseconds(90))
                if !Task.isCancelled { scroll() }
            }
        case .hover, .pinch: break
        }
    }

    private func scroll() {
        guard let going = wheel else { return }
        wheel = nil
        if let fields = AndroidSwipe.scrolling(at: going.at, by: going.by).fields { send(fields) }
    }

    private func finish() {
        guard let done = path else { return }
        path = nil
        if let fields = AndroidSwipe(from: done.from, to: done.to, seconds: Date.now.timeIntervalSince(done.began)).fields { send(fields) }
    }

    private func stream() async {
        guard errorText == nil else { return }
        guard let api else { return errorText = "Pair Hermes first." }
        control.api = api
        control.say = { show($0) }
        do {
            var state = try await api.androidState()
            if !state.ready { return errorText = "The phone isn't set up yet. Do that in Settings, under Integrations." }
            if !state.running { state = try await api.androidStart() }
            let deadline = Date.now.addingTimeInterval(150)
            while !state.running {
                guard Date.now < deadline else { return errorText = "The phone is taking too long to start." }
                try await Task.sleep(for: .seconds(1.5))
                state = try await api.androidState()
            }
            var seq = 0
            while !Task.isCancelled {
                if let frame = try await api.androidFrame(after: seq, size: 1920) {
                    seq = frame.seq
                    if let picture = UIImage(data: frame.jpeg) { image = picture }
                }
            }
        } catch {
            if Task.isCancelled { return }
            // A picture that has stopped would pass for a live one, so it goes and the reason shows.
            image = nil
            errorText = AppStore.friendly(error)
        }
    }

    private func key(_ name: String) { send(["kind": "key", "key": name]) }

    private func send(_ fields: [String: any Sendable]) { control.send(fields) }

    private func show(_ text: String) {
        withAnimation { notice = text }
        Task {
            try? await Task.sleep(for: .seconds(2.4))
            withAnimation { if notice == text { notice = nil } }
        }
    }
}

/// Opens the Android phone from the inbox: a button in the top bar while it's on in Settings.
struct AndroidPhoneButton: View {
    @Environment(AppStore.self) private var store
    @AppStorage(Integrations.androidPhone) private var on = false
    @State private var open = false

    var body: some View {
        if on, !store.isDemo {
            GlassCircleButton(systemName: "candybarphone", label: "Android phone") {
                Haptics.tap()
                open = true
            }
            .fullScreenCover(isPresented: $open) {
                NavigationStack { AndroidPhoneView() }.environment(store)
            }
        }
    }
}

/// Setting up the Android phone, a step at a time, and who may use it: turn it on, get it from Google, sign in
/// and add apps, then choose bots.
struct AndroidSettingsView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @AppStorage(Integrations.androidPhone) private var on = false
    @AppStorage(BrowserPiP.phoneAutoKey) private var auto = true
    @AppStorage("androidPhone.signedIn") private var signedIn = false
    @State private var state: AndroidState?
    @State private var errorText: String?
    @State private var asking = false
    @State private var open = false
    @State private var busy = false
    @State private var choices = SavedChoices<[String]>()

    /// The bots that may use it, with a change you just made.
    private var chosen: [String] { choices.shown ?? state?.bots ?? [] }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                GlassCircleButton(systemName: "chevron.left", label: "Back") { dismiss() }
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        Text("Android phone").font(.system(size: scaled(26), weight: .bold))
                        Text("Beta").font(.system(size: scaled(12), weight: .semibold))
                            .padding(.horizontal, 8).padding(.vertical, 3)
                            .background(Theme.fill, in: Capsule())
                    }
                    Text("A phone that runs on your \(Host.name), for things only an app can do. Your bots use it, and you can watch or take over from here.")
                        .font(.system(size: scaled(15))).foregroundStyle(Theme.secondary)
                }
                SettingsCard {
                    ToggleRow(title: "Android phone", subtitle: "While it's off, no bot can reach it and it's shut down", isOn: $on, held: "androidPhone")
                }
                if let state, !state.supported {
                    note(state.reason ?? "This computer can't run the phone.")
                } else if on {
                    if let state { steps(state) } else { note(errorText ?? "Checking your \(Host.name)") }
                }
            }
            .padding(16)
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
        }
        .foregroundStyle(Theme.primary)
        .background(Theme.surface)
        .toolbar(.hidden, for: .navigationBar)
        .onChange(of: on) { store.syncIntegrations(changed: ["androidPhone"]) }
        .task { await follow() }
        .fullScreenCover(isPresented: $open) { NavigationStack { AndroidPhoneView() }.environment(store) }
        .alert("Get Android from Google?", isPresented: $asking) {
            Button("Agree and download") { Task { await setUp(agreed: true) } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Your \(Host.name) downloads the phone from Google, about 3 GB. Agreeing accepts the Android SDK license, linked on this page.")
        }
    }

    @ViewBuilder private func steps(_ state: AndroidState) -> some View {
        step(1, "Get the phone", done: state.ready) {
            if let job = state.job, job.error == nil {
                Text(job.step ?? "Working on it").font(.system(size: scaled(15), weight: .medium))
                if let fraction = job.fraction { ProgressView(value: fraction) } else { ProgressView().controlSize(.regular) }
                caption("You can leave this page. It carries on.")
            } else if !state.ready {
                caption(state.tools ? "Google's Android tools are already on your \(Host.name), so this is quick."
                        : "It comes from Google and takes about \(state.needs / 1_000_000_000) GB with room for apps. Your \(Host.name) has \(state.room / 1_000_000_000) GB free.")
                if let problem = state.job?.error { warning(problem) }
                if !state.tools, let terms = URL(string: "https://developer.android.com/studio/terms") {
                    Link("Read Google's terms", destination: terms).font(.system(size: scaled(14), weight: .semibold))
                }
                Button(state.job?.error == nil ? "Set up the phone" : "Try again") {
                    if state.tools { Task { await setUp(agreed: false) } } else { asking = true }
                }
                .buttonStyle(EntryButtonStyle(primary: true))
                .disabled(!state.hasRoom || busy)
                if !state.hasRoom { warning("Free up some space on your \(Host.name) first.") }
            } else {
                caption("It turns on when it's needed and off after 15 minutes of quiet. While on, it uses 6 to 9 GB of memory.")
            }
        }
        if state.ready, !state.working {
            step(2, "Sign in and add apps", done: signedIn) {
                caption("Open the phone, then the Play Store, and sign in with a Google account. One made just for your bots keeps your own mail, photos and payments out of their reach.")
                caption("Install the apps your bots need and sign in to each. Skip adding a payment method unless you want one there.")
                HStack(spacing: 10) {
                    Button(state.running ? "Open the phone" : "Turn on and open") { open = true }
                        .buttonStyle(EntryButtonStyle(primary: !signedIn))
                    if !signedIn {
                        Button("I've signed in") { signedIn = true }.buttonStyle(EntryButtonStyle(primary: false))
                    } else if state.running {
                        Button("Turn off") { Task { await act { try await $0.androidStop() } } }
                            .buttonStyle(EntryButtonStyle(primary: false)).disabled(busy)
                    }
                }
            }
            step(3, "Choose your bots", done: !chosen.isEmpty) {
                caption("Only the ones you turn on can use the phone. They can see everything on it.")
                ForEach(store.profiles(also: chosen), id: \.self) { profile in
                    Toggle(isOn: Binding(get: { chosen.contains(profile) }, set: { choose(profile, $0) })) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(store.displayName(handle: profile)).font(.system(size: scaled(16)))
                            if let absence = store.absence(of: profile) { caption(absence) }
                        }
                    }
                    .tint(.green)
                }
                if let problem = choices.problem { warning(problem) }
            }
            step(4, "Try it", done: false) {
                caption("Ask a bot you chose: “Open the Play Store on the Android phone and tell me what's there.” The phone comes up small beside the chat.")
                caption("Bots ask you before a tap that buys, sends, posts, installs, deletes or agrees to something. They go by the words on the screen, so keep an eye on apps that handle money.")
            }
            SettingsCard {
                ToggleRow(title: "Show the phone as a bot uses it", subtitle: "A small live picture in a corner of the chat", isOn: $auto)
            }
        }
        if let errorText { warning(errorText) }
    }

    private func step(_ number: Int, _ title: String, done: Bool, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Image(systemName: done ? "checkmark.circle.fill" : "\(number).circle").foregroundStyle(done ? .green : Theme.secondary)
                    .font(.system(size: scaled(20))).accessibilityLabel(done ? "Done" : "Step \(number)")
                Text(title).font(.system(size: scaled(18), weight: .semibold))
            }
            content()
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.surfaceRaised, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private func caption(_ text: String) -> some View {
        Text(text).font(.system(size: scaled(14))).foregroundStyle(Theme.secondary).fixedSize(horizontal: false, vertical: true)
    }

    private func warning(_ text: String) -> some View {
        Text(text).font(.system(size: scaled(14))).foregroundStyle(Theme.danger).fixedSize(horizontal: false, vertical: true)
    }

    private func note(_ text: String) -> some View { caption(text).padding(.horizontal, 4) }

    /// Follows setup along, and the phone being turned on or off elsewhere.
    private func follow() async {
        #if DEBUG
        if let made = AndroidState.debug { return state = made }
        #endif
        while !Task.isCancelled {
            if !busy {
                do {
                    try await choices.read {
                        state = try await store.bridgeAPI?.androidState()
                        return state?.bots ?? []
                    }
                    errorText = nil
                } catch {
                    if Task.isCancelled { return }
                    if state == nil { errorText = AppStore.friendly(error) }
                }
            }
            try? await Task.sleep(for: .seconds(state?.working == true || state?.starting == true ? 1 : 4))
        }
    }

    private func setUp(agreed: Bool) async { await act { try await $0.androidSetUp(agreed: agreed) } }

    private func choose(_ profile: String, _ may: Bool) {
        guard let api = store.bridgeAPI else { return errorText = "Pair Hermes first." }
        choices.change {
            $0.removeAll { $0 == profile }
            if may { $0.append(profile) }
        } save: { try await api.androidBots($0).bots }
    }

    private func act(_ work: (HermesAPI) async throws -> AndroidState) async {
        guard let api = store.bridgeAPI else { return errorText = "Pair Hermes first." }
        busy = true
        defer { busy = false }
        do {
            state = try await work(api)
            errorText = nil
        } catch {
            errorText = AppStore.friendly(error)
        }
    }
}

#if DEBUG
extension AndroidState {
    /// `HERMES_ANDROID=new`, `getting`, `failed` or `ready` shows that point of setting up, with no computer.
    static var debug: AndroidState? {
        guard let point = ProcessInfo.processInfo.environment["HERMES_ANDROID"] else { return nil }
        var made = AndroidState(on: true, supported: true, tools: false, made: false, running: false, starting: false, bots: [],
                                room: 96_000_000_000, needs: 15_000_000_000)
        switch point {
        case "getting": made.job = Job(step: "Downloading Google's Android tools", fraction: 0.42)
        case "failed": made.job = Job(step: nil, fraction: nil, error: "The download from Google didn't finish. Check the connection and try again.")
        case "ready": (made.tools, made.made, made.running, made.needs) = (true, true, true, 0)
        default: break
        }
        return made
    }
}
#endif

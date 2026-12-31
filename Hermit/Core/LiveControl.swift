import Foundation
import UIKit

/// What a live view (the computer's screen, the bot browser, the Android phone) is told by a keyboard: words
/// as they're typed, or a key that isn't a letter. See docs/MAC-SCREEN.md.
enum LiveKey: Equatable {
    case text(String)
    case key(String, [String])
    case copy, cut, paste

    /// Keys that type nothing, by where they are on a keyboard. Letters, Return and Delete arrive as typing.
    static let named: [UIKeyboardHIDUsage: String] = [
        .keyboardEscape: "Escape", .keyboardTab: "Tab", .keyboardLeftArrow: "Left", .keyboardRightArrow: "Right",
        .keyboardUpArrow: "Up", .keyboardDownArrow: "Down", .keyboardHome: "Home", .keyboardEnd: "End",
        .keyboardPageUp: "PageUp", .keyboardPageDown: "PageDown", .keyboardDeleteForward: "Delete",
        .keyboardF1: "F1", .keyboardF2: "F2", .keyboardF3: "F3", .keyboardF4: "F4", .keyboardF5: "F5", .keyboardF6: "F6",
        .keyboardF7: "F7", .keyboardF8: "F8", .keyboardF9: "F9", .keyboardF10: "F10", .keyboardF11: "F11", .keyboardF12: "F12",
    ]
    /// These type something alone, and are keys only when held with Command, Control or Option.
    private static let withModifiers: [UIKeyboardHIDUsage: String] = [
        .keyboardReturnOrEnter: "Enter", .keypadEnter: "Enter", .keyboardDeleteOrBackspace: "Backspace", .keyboardSpacebar: "Space",
    ]
    /// The letters and signs a shortcut can use.
    static let shortcuts = "abcdefghijklmnopqrstuvwxyz0123456789[]-=,./;'\\`".map(String.init)

    static func names(_ flags: UIKeyModifierFlags) -> [String] {
        [(UIKeyModifierFlags.shift, "shift"), (.control, "control"), (.alternate, "option"), (.command, "command")]
            .filter { flags.contains($0.0) }.map(\.1)
    }

    /// What a press on a real keyboard means, or nil when it's typing, which the system turns into words itself:
    /// it knows the layout, the accents and how fast a held key repeats.
    static func pressed(_ code: UIKeyboardHIDUsage, letter: String, flags: UIKeyModifierFlags) -> LiveKey? {
        if let name = named[code] { return .key(name, names(flags)) }
        if let name = withModifiers[code] {
            return flags.isDisjoint(with: [.command, .control, .alternate]) ? nil : .key(name, names(flags))
        }
        // Option with a letter types a sign, so only Command and Control make it a shortcut.
        guard !flags.isDisjoint(with: [.command, .control]), shortcuts.contains(letter.lowercased()) else { return nil }
        return shortcut(letter.lowercased(), names(flags))
    }

    /// Copy, cut and paste carry the clipboard between the two devices. The rest are only keys.
    static func shortcut(_ letter: String, _ modifiers: [String]) -> LiveKey {
        guard modifiers == ["command"] else { return .key(letter, modifiers) }
        switch letter {
        case "c": return .copy
        case "x": return .cut
        case "v": return .paste
        default: return .key(letter, modifiers)
        }
    }

    /// The same key where Mac habits mean something else: the bot browser is Chrome on Linux, where Control does
    /// what Command does, and a word is skipped with Control rather than Option.
    var onLinux: LiveKey {
        guard case .key(let name, var held) = self else { return self }
        if held.contains("command") {
            let edges = ["Left": "Home", "Right": "End"], ends = ["Up": "Home", "Down": "End"]
            if let edge = edges[name] { return .key(edge, held.filter { $0 != "command" }) }
            if let end = ends[name] { return .key(end, held.map { $0 == "command" ? "control" : $0 }) }
        }
        if held.contains("option"), ["Left", "Right", "Backspace", "Delete"].contains(name) {
            held = held.map { $0 == "option" ? "control" : $0 }
        }
        return .key(name, held)
    }

    /// Android's own names for the keys it has.
    var onAndroid: String? {
        guard case .key(let name, let held) = self, held.allSatisfy({ $0 == "shift" }) else { return nil }
        return ["Escape": "back", "Tab": "tab", "Left": "left", "Right": "right", "Up": "up", "Down": "down", "Home": "home_key",
                "End": "end_key", "PageUp": "page_up", "PageDown": "page_down", "Delete": "forward_delete", "Enter": "enter",
                "Backspace": "delete"][name]
    }
}

/// Input waiting to go, in the order it was made. While one is on its way the next ones gather: the pointer's
/// latest place replaces its last, scrolling adds up and letters join, so a slow connection falls behind by one
/// request rather than by hundreds.
struct LiveQueue {
    private(set) var waiting: [[String: any Sendable]] = []

    var isEmpty: Bool { waiting.isEmpty }

    mutating func add(_ fields: [String: any Sendable]) {
        guard var last = waiting.last, let kind = fields["kind"] as? String, last["kind"] as? String == kind,
              last["tab"] as? String == fields["tab"] as? String else { return waiting.append(fields) }
        switch kind {
        case "move": last = fields
        case "scroll":
            guard (last["modifiers"] as? [String] ?? []) == (fields["modifiers"] as? [String] ?? []) else { return waiting.append(fields) }
            let sum = { (name: String) in (last[name] as? Double ?? 0) + (fields[name] as? Double ?? 0) }
            let (dx, dy) = (sum("dx"), sum("dy"))
            last = fields
            last["dx"] = dx
            last["dy"] = dy
        case "text":
            let joined = (last["text"] as? String ?? "") + (fields["text"] as? String ?? "")
            guard joined.count <= 1000 else { return waiting.append(fields) }
            last["text"] = joined
        default: return waiting.append(fields)
        }
        waiting[waiting.count - 1] = last
    }

    mutating func next() -> [String: any Sendable]? { waiting.isEmpty ? nil : waiting.removeFirst() }
    mutating func clear() { waiting = [] }
}

/// Sends a live view's pointer, keys and clipboard, one at a time and in order.
@MainActor @Observable
final class LiveControl {
    enum Place { case screen, page, phone }

    let place: Place
    /// Whether the keyboard goes to the live view, which on a phone also brings the keyboard up.
    var typing = false
    /// A real pointer is over the picture, so none is drawn.
    var pointing = false
    /// Modifiers tapped on the key bar, held for the next key.
    var latched: [String] = []
    /// Only watching: this is the very Mac the app is on, and its pointer can't chase itself.
    var watchOnly = false
    /// What the bridge takes. One too old to say gets whole taps and drags, as it always has.
    @ObservationIgnored var level = 0
    /// Sent with everything: the browser's tab.
    @ObservationIgnored var tab: String?
    @ObservationIgnored var api: HermesAPI?
    @ObservationIgnored var say: (String) -> Void = { _ in }

    @ObservationIgnored private var queue = LiveQueue()
    @ObservationIgnored private var sending = false
    @ObservationIgnored private var button: String?
    @ObservationIgnored private var at = CGPoint.zero
    @ObservationIgnored private var stroke: [CGPoint] = []
    @ObservationIgnored private var heartbeat: Task<Void, Never>?

    init(_ place: Place) { self.place = place }

    // MARK: The pointer

    func move(to spot: CGPoint) {
        at = spot
        if button != nil, level < 2 { return stroke.append(spot) }
        send(spotted("move", spot))
    }

    func down(at spot: CGPoint, secondary: Bool = false, clicks: Int = 1, modifiers: [String] = []) {
        guard !watchOnly else { return say("This is the Mac you're on, so it's only shown here") }
        up(at: at)
        button = secondary ? "right" : "left"
        at = spot
        guard level >= 2 else { return stroke = [spot] }
        var fields = spotted("down", spot)
        fields["button"] = button
        fields["clicks"] = min(3, max(1, clicks))
        fields["modifiers"] = taking(modifiers)
        send(fields)
        // The bridge lets a button go when it hears nothing, in case the connection went. Holding still isn't that.
        heartbeat = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(2))
                guard !Task.isCancelled, let self, self.button != nil else { return }
                self.move(to: self.at)
            }
        }
    }

    /// Lets go of the button, where there's one down.
    func up(at spot: CGPoint, clicks: Int = 1) {
        guard let held = button else { return }
        button = nil
        heartbeat?.cancel()
        at = spot
        if level >= 2 {
            var fields = spotted("up", spot)
            fields["button"] = held
            fields["clicks"] = min(3, max(1, clicks))
            return send(fields)
        }
        let path = stroke + [spot]
        stroke = []
        let moved = path.contains { hypot($0.x - path[0].x, $0.y - path[0].y) > 0.006 }
        if held == "right" { return send(spotted("rightclick", spot)) }
        if moved { return send(["kind": "drag", "points": path.map { [Double($0.x), Double($0.y)] }]) }
        var fields = spotted("tap", spot)
        fields["clicks"] = clicks >= 2 ? 2 : 1
        send(fields)
    }

    func click(at spot: CGPoint, secondary: Bool = false, clicks: Int = 1) {
        down(at: spot, secondary: secondary, clicks: clicks)
        up(at: spot, clicks: clicks)
    }

    /// `by` is how far the content goes, in the screen's or the page's own points.
    func scroll(at spot: CGPoint, by delta: CGSize, modifiers: [String] = []) {
        guard delta != .zero else { return }
        var fields = spotted("scroll", spot)
        fields["dx"] = Double(-delta.width)
        fields["dy"] = Double(-delta.height)
        if !modifiers.isEmpty { fields["modifiers"] = modifiers }
        send(fields)
    }

    private func spotted(_ kind: String, _ spot: CGPoint) -> [String: any Sendable] {
        ["kind": kind, "x": Double(spot.x), "y": Double(spot.y)]
    }

    // MARK: The keyboard

    private func taking(_ modifiers: [String]) -> [String] {
        defer { if !latched.isEmpty { latched = [] } }
        return ["shift", "control", "option", "command"].filter { modifiers.contains($0) || latched.contains($0) }
    }

    func press(_ pressed: LiveKey) {
        switch pressed {
        case .text(let text):
            let held = latched.isEmpty ? [] : taking([])
            // A modifier tapped on the key bar makes the next letter a shortcut.
            if !held.isEmpty, held != ["shift"], LiveKey.shortcuts.contains(text.lowercased()) {
                return press(LiveKey.shortcut(text.lowercased(), held))
            }
            if text == "\n" { return key(.key("Enter", held)) }
            if text == "\t" { return key(.key("Tab", held)) }
            type(held == ["shift"] ? text.uppercased() : text)
        case .key(let name, let modifiers): key(.key(name, taking(modifiers)))
        case .copy: copy(cutting: false)
        case .cut: copy(cutting: true)
        case .paste:
            guard UIPasteboard.general.hasStrings, let text = UIPasteboard.general.string else { return say("There's no text to paste") }
            paste(text)
        }
    }

    private func type(_ text: String) {
        guard !text.isEmpty else { return }
        send(place == .page && level >= 2 ? ["kind": "text", "text": text, "keys": true] : ["kind": "text", "text": text])
    }

    private func key(_ pressed: LiveKey) {
        switch place {
        case .phone:
            guard let name = pressed.onAndroid else { return }
            send(["kind": "key", "key": name])
        case .page, .screen:
            guard case .key(let name, let modifiers) = place == .page ? pressed.onLinux : pressed else { return }
            send(["kind": "key", "key": name, "modifiers": modifiers])
        }
    }

    // MARK: The clipboard

    /// Copies what's selected over there onto this device's clipboard.
    func copy(cutting: Bool) {
        guard place != .phone else { return say("Copying from the phone isn't possible yet") }
        guard place == .page || level >= 2 else { return key(.key(cutting ? "x" : "c", ["command"])) }
        // On a page the words are read from it, and cutting is reading, then deleting.
        send(["kind": place == .screen && cutting ? "cut" : "copy"]) { [weak self] data in
            struct Copied: Decodable { let text: String? }
            guard let self else { return }
            let text = (try? JSONDecoder().decode(Copied.self, from: data))?.text ?? ""
            guard !text.isEmpty else { return self.say("Nothing's selected") }
            UIPasteboard.general.string = text
            self.say("Copied")
            if cutting, self.place == .page { self.key(.key("Delete", [])) }
        }
    }

    func paste(_ text: String) {
        guard !text.isEmpty else { return say("There's no text to paste") }
        let fitted = Self.fitting(text)
        if fitted.count < text.count { say("That's too long to paste whole, so only the start went") }
        switch place {
        case .screen: send(level >= 2 ? ["kind": "paste", "text": fitted] : ["kind": "text", "text": fitted])
        case .page: send(["kind": "text", "text": fitted, "paste": true])
        case .phone: send(["kind": "text", "text": fitted])
        }
    }

    /// As much of a long text as one request carries.
    nonisolated static func fitting(_ text: String, bytes: Int = 40_000) -> String {
        guard text.utf8.count > bytes else { return text }
        var used = 0
        return String(text.prefix { character in
            used += character.utf8.count
            return used <= bytes
        })
    }

    // MARK: Sending

    @ObservationIgnored private var answers: [Int: (Data) -> Void] = [:]
    @ObservationIgnored private var asked = 0

    func send(_ fields: [String: any Sendable], then answer: ((Data) -> Void)? = nil) {
        guard !watchOnly else { return }
        var fields = fields
        if place == .page {
            guard let tab else { return }
            fields["tab"] = tab
        }
        if let answer {
            asked += 1
            answers[asked] = answer
            fields["asked"] = asked
        }
        queue.add(fields)
        guard !sending else { return }
        sending = true
        Task { await drain() }
    }

    private func drain() async {
        defer { sending = false }
        while var fields = queue.next() {
            let answer = (fields.removeValue(forKey: "asked") as? Int).flatMap { answers.removeValue(forKey: $0) }
            do {
                guard let api else { return queue.clear() }
                let data = try await api.browserPost(path, fields)
                answer?(data)
            } catch {
                // What was typed after something that failed would land out of place, so it goes too. Letting go of
                // the button still does: a stuck one is worse.
                let release = queue.waiting.last { $0["kind"] as? String == "up" }
                queue.clear()
                answers = [:]
                if let release, fields["kind"] as? String != "up" { queue.add(release) }
                say(AppStore.friendly(error))
            }
        }
    }

    private var path: String {
        switch place {
        case .screen: "/screen/input"
        case .page: "/browser/input"
        case .phone: "/android/input"
        }
    }

    /// What this start of the Mac is called, to tell the Mac the app is on from another. See `boot` in the bridge.
    nonisolated static var boot: String? {
        guard Device.isMac else { return nil }
        var size = 0
        guard sysctlbyname("kern.bootsessionuuid", nil, &size, nil, 0) == 0, size > 1 else { return nil }
        var bytes = [UInt8](repeating: 0, count: size)
        guard sysctlbyname("kern.bootsessionuuid", &bytes, &size, nil, 0) == 0 else { return nil }
        return String(decoding: bytes.prefix { $0 != 0 }, as: UTF8.self)
    }
}

/// Whether a live view has the keyboard, so the app's own menu shortcuts step aside for the screen it shows.
@MainActor @Observable
final class LiveFocus {
    static let shared = LiveFocus()
    var taken = false {
        didSet { if taken != oldValue, Device.isMac { UIMenuSystem.main.setNeedsRebuild() } }
    }
}

/// Lets an iPhone turn on its side while a live view is open. The rest of Hermit stays upright there.
@MainActor
enum LiveRotation {
    private(set) static var open = 0

    static var allowed: UIInterfaceOrientationMask {
        UIDevice.current.userInterfaceIdiom == .phone && open == 0 ? .portrait
            : UIDevice.current.userInterfaceIdiom == .phone ? .allButUpsideDown : .all
    }

    static func opened() {
        open += 1
        update()
        #if DEBUG
        // HERMES_SIDEWAYS=1 turns an iPhone on its side as a live view opens, for a simulator nobody can turn.
        guard ProcessInfo.processInfo.environment["HERMES_SIDEWAYS"] == "1" else { return }
        Task {
            // Once it's up: a view still sliding in isn't asked which way round it goes.
            try? await Task.sleep(for: .seconds(1))
            for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
                scene.requestGeometryUpdate(.iOS(interfaceOrientations: .landscapeRight)) { print("sideways: \($0)") }
            }
        }
        #endif
    }
    static func closed() { open = max(0, open - 1); update() }

    private static func update() {
        guard UIDevice.current.userInterfaceIdiom == .phone else { return }
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
            for window in scene.windows {
                var top = window.rootViewController
                while let controller = top {
                    controller.setNeedsUpdateOfSupportedInterfaceOrientations()
                    top = controller.presentedViewController
                }
            }
            if open == 0, scene.effectiveGeometry.interfaceOrientation.isLandscape {
                scene.requestGeometryUpdate(.iOS(interfaceOrientations: .portrait))
            }
        }
    }
}

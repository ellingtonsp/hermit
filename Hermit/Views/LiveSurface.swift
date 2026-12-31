import SwiftUI
import UIKit

/// The hands on a live view: fingers, a mouse or trackpad, and a keyboard. Through UIKit, so one finger, two
/// fingers, a held finger, a click and a wheel can be told apart, and so the keys come straight here with no
/// field to type in first.
struct LiveSurface: UIViewRepresentable {
    enum Phase { case began, changed, ended }

    enum Touch {
        case tap(CGPoint)
        /// Two fingers tapped together: a right-click.
        case secondaryTap(CGPoint)
        /// Movement since the last report, with how many fingers are down.
        case pan(CGPoint, CGSize, fingers: Int, ended: Bool)
        /// A finger held still, then moved: a drag.
        case hold(CGPoint, CGSize, Phase)
        /// Two fingers spread or closed since the last report.
        case pinch(CGPoint, CGFloat)
        /// A mouse or a trackpad's pointer, with no button down.
        case hover(CGPoint)
        case mouse(CGPoint, Phase, secondary: Bool, clicks: Int, modifiers: [String])
        /// A wheel, or two fingers on a trackpad.
        case wheel(CGPoint, CGSize, ended: Bool, modifiers: [String])
    }

    let control: LiveControl
    /// Read here so a change to it updates the view.
    let typing: Bool
    let report: (Touch) -> Void

    init(control: LiveControl, report: @escaping (Touch) -> Void) {
        self.control = control
        typing = control.typing
        self.report = report
    }

    func makeUIView(context: Context) -> LiveSurfaceView { LiveSurfaceView(control: control, report: report) }

    func updateUIView(_ view: LiveSurfaceView, context: Context) {
        view.report = report
        // After this update: taking the keyboard changes what the bar shows, which is another update.
        if typing != view.isFirstResponder { Task { @MainActor in view.follow() } }
    }
}

final class LiveSurfaceView: UIView, UIKeyInput {
    var report: (LiveSurface.Touch) -> Void
    private let control: LiveControl
    private var lastHold: CGPoint = .zero
    private var mouse: UITouch?
    /// Where the pointer was last. A scroll's own place drifts as it goes, though the pointer hasn't moved.
    private var pointed: CGPoint?
    private var repeating: Task<Void, Never>?
    private var repeatingCode: UIKeyboardHIDUsage?
    private var lastShortcut: (key: LiveKey, command: Bool, at: TimeInterval)?

    init(control: LiveControl, report: @escaping (LiveSurface.Touch) -> Void) {
        self.control = control
        self.report = report
        super.init(frame: .zero)
        backgroundColor = .clear
        isMultipleTouchEnabled = true
        let fingers = [NSNumber(value: UITouch.TouchType.direct.rawValue), NSNumber(value: UITouch.TouchType.pencil.rawValue)]
        let tap = UITapGestureRecognizer(target: self, action: #selector(tapped))
        let secondary = UITapGestureRecognizer(target: self, action: #selector(secondaryTapped))
        secondary.numberOfTouchesRequired = 2
        let one = UIPanGestureRecognizer(target: self, action: #selector(panned))
        one.maximumNumberOfTouches = 1
        let two = UIPanGestureRecognizer(target: self, action: #selector(panned))
        two.minimumNumberOfTouches = 2
        let hold = UILongPressGestureRecognizer(target: self, action: #selector(held))
        hold.minimumPressDuration = 0.35
        // A quick swipe fails the hold at once and pans; a finger kept still first becomes a drag.
        one.require(toFail: hold)
        tap.require(toFail: hold)
        let pinch = UIPinchGestureRecognizer(target: self, action: #selector(pinched))
        // The mouse isn't a finger: its clicks come as plain touches below, at once, with their button.
        [tap, secondary, one, two, hold, pinch].forEach {
            $0.allowedTouchTypes = fingers
            addGestureRecognizer($0)
        }
        let wheel = UIPanGestureRecognizer(target: self, action: #selector(wheeled))
        wheel.allowedScrollTypesMask = .all
        wheel.allowedTouchTypes = []
        addGestureRecognizer(wheel)
        // UIKit keeps the right button's touches from a view, and gives them only to a gesture that asks for them.
        let right = UITapGestureRecognizer(target: self, action: #selector(rightClicked))
        right.buttonMaskRequired = .secondary
        // A finger has no buttons, and passes for the right one here unless it's left out.
        right.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.indirectPointer.rawValue)]
        addGestureRecognizer(right)
        addGestureRecognizer(UIHoverGestureRecognizer(target: self, action: #selector(hovered)))
    }

    required init?(coder: NSCoder) { fatalError("Made in code") }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        // On a Mac the keyboard is already there, so the picture takes it at once.
        if window != nil, Device.isMac { becomeFirstResponder() }
        if window == nil { stopRepeating() }
    }

    // MARK: Fingers

    @objc private func tapped(_ recognizer: UITapGestureRecognizer) { report(.tap(recognizer.location(in: self))) }

    @objc private func secondaryTapped(_ recognizer: UITapGestureRecognizer) { report(.secondaryTap(recognizer.location(in: self))) }

    @objc private func panned(_ recognizer: UIPanGestureRecognizer) {
        let moved = recognizer.translation(in: self)
        recognizer.setTranslation(.zero, in: self)
        let ended = recognizer.state == .ended || recognizer.state == .cancelled
        guard ended || recognizer.state == .began || recognizer.state == .changed else { return }
        report(.pan(recognizer.location(in: self), CGSize(width: moved.x, height: moved.y),
                    fingers: recognizer.minimumNumberOfTouches > 1 ? 2 : 1, ended: ended))
    }

    @objc private func held(_ recognizer: UILongPressGestureRecognizer) {
        let point = recognizer.location(in: self)
        let delta = CGSize(width: point.x - lastHold.x, height: point.y - lastHold.y)
        lastHold = point
        switch recognizer.state {
        case .began: report(.hold(point, .zero, .began))
        case .changed: report(.hold(point, delta, .changed))
        case .ended, .cancelled: report(.hold(point, delta, .ended))
        default: break
        }
    }

    @objc private func pinched(_ recognizer: UIPinchGestureRecognizer) {
        guard recognizer.state == .changed else { return }
        report(.pinch(recognizer.location(in: self), recognizer.scale))
        recognizer.scale = 1
    }

    // MARK: A mouse or a trackpad

    @objc private func hovered(_ recognizer: UIHoverGestureRecognizer) {
        guard mouse == nil, recognizer.state == .began || recognizer.state == .changed else { return }
        let point = recognizer.location(in: self)
        pointed = point
        report(.hover(point))
    }

    @objc private func rightClicked(_ recognizer: UITapGestureRecognizer) {
        if Device.isMac { becomeFirstResponder() }
        let point = recognizer.location(in: self)
        pointed = point
        let names = LiveKey.names(recognizer.modifierFlags.subtracting(.control))
        report(.mouse(point, .began, secondary: true, clicks: 1, modifiers: names))
        report(.mouse(point, .ended, secondary: true, clicks: 1, modifiers: names))
    }

    @objc private func wheeled(_ recognizer: UIPanGestureRecognizer) {
        let moved = recognizer.translation(in: self)
        recognizer.setTranslation(.zero, in: self)
        let ended = recognizer.state == .ended || recognizer.state == .cancelled
        guard ended || recognizer.state == .began || recognizer.state == .changed else { return }
        report(.wheel(pointed ?? recognizer.location(in: self), CGSize(width: moved.x, height: moved.y), ended: ended,
                      modifiers: LiveKey.names(recognizer.modifierFlags)))
    }

    private func pointer(in touches: Set<UITouch>) -> UITouch? { touches.first { $0.type == .indirectPointer } }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard mouse == nil, let touch = pointer(in: touches) else { return super.touchesBegan(touches, with: event) }
        if Device.isMac { becomeFirstResponder() }
        let flags = event?.modifierFlags ?? []
        // The right button, or Control and a click, which is the same on any Mac, goes to `rightClicked`.
        guard event?.buttonMask.contains(.secondary) != true, !flags.contains(.control) else { return }
        mouse = touch
        tell(touch, .began, flags)
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let mouse, touches.contains(mouse) else { return super.touchesMoved(touches, with: event) }
        tell(mouse, .changed, event?.modifierFlags ?? [])
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let mouse, touches.contains(mouse) else { return super.touchesEnded(touches, with: event) }
        tell(mouse, .ended, event?.modifierFlags ?? [])
        self.mouse = nil
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let mouse, touches.contains(mouse) else { return super.touchesCancelled(touches, with: event) }
        tell(mouse, .ended, [])
        self.mouse = nil
    }

    private func tell(_ touch: UITouch, _ phase: LiveSurface.Phase, _ flags: UIKeyModifierFlags) {
        pointed = touch.location(in: self)
        report(.mouse(touch.location(in: self), phase, secondary: false, clicks: touch.tapCount, modifiers: LiveKey.names(flags)))
    }

    // MARK: The keyboard

    /// Takes or gives back the keyboard, as the bar's button asks.
    func follow() {
        guard window != nil, control.typing != isFirstResponder else { return }
        _ = control.typing ? becomeFirstResponder() : resignFirstResponder()
    }

    override var canBecomeFirstResponder: Bool { !control.watchOnly }

    @discardableResult override func becomeFirstResponder() -> Bool {
        let took = super.becomeFirstResponder()
        if took { LiveFocus.shared.taken = true }
        if took, !control.typing { Task { @MainActor [control, weak self] in if self?.isFirstResponder == true { control.typing = true } } }
        return took
    }

    @discardableResult override func resignFirstResponder() -> Bool {
        stopRepeating()
        let gave = super.resignFirstResponder()
        if gave { LiveFocus.shared.taken = false }
        if gave, control.typing { Task { @MainActor [control, weak self] in if self?.isFirstResponder != true { control.typing = false } } }
        return gave
    }

    var hasText: Bool { true }
    func insertText(_ text: String) { control.press(.text(text)) }
    func deleteBackward() { control.press(.key("Backspace", [])) }

    // The keys as they are: nothing guessed, corrected or capitalized on the way.
    var autocorrectionType: UITextAutocorrectionType { get { .no } set {} }
    var autocapitalizationType: UITextAutocapitalizationType { get { .none } set {} }
    var spellCheckingType: UITextSpellCheckingType { get { .no } set {} }
    var smartQuotesType: UITextSmartQuotesType { get { .no } set {} }
    var smartDashesType: UITextSmartDashesType { get { .no } set {} }
    var smartInsertDeleteType: UITextSmartInsertDeleteType { get { .no } set {} }

    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        var rest = presses
        for press in presses {
            guard let key = press.key,
                  let pressed = LiveKey.pressed(key.keyCode, letter: key.charactersIgnoringModifiers, flags: key.modifierFlags) else { continue }
            rest.remove(press)
            shortcut(pressed, command: false)
            // A key held down repeats, which the system does only for typing. Not with Command: a Mac never says
            // that key came up.
            if !key.modifierFlags.contains(.command) { startRepeating(pressed, key.keyCode) }
        }
        if !rest.isEmpty { super.pressesBegan(rest, with: event) }
    }

    override func pressesEnded(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        if presses.contains(where: { $0.key?.keyCode == repeatingCode }) { stopRepeating() }
        super.pressesEnded(presses, with: event)
    }

    override func pressesCancelled(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        stopRepeating()
        super.pressesCancelled(presses, with: event)
    }

    private func startRepeating(_ key: LiveKey, _ code: UIKeyboardHIDUsage) {
        stopRepeating()
        repeatingCode = code
        repeating = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(420))
            // Never for good, should the key coming up be missed.
            for _ in 0..<400 {
                guard !Task.isCancelled, let self, self.isFirstResponder, UIApplication.shared.applicationState == .active else { return }
                self.control.press(key)
                try? await Task.sleep(for: .milliseconds(45))
            }
        }
    }

    private func stopRepeating() {
        repeating?.cancel()
        repeating = nil
        repeatingCode = nil
    }

    /// Shortcuts can arrive twice, as a press and as a command, so the second of a pair is dropped.
    private func shortcut(_ key: LiveKey, command: Bool) {
        let now = ProcessInfo.processInfo.systemUptime
        if let last = lastShortcut, last.key == key, last.command != command, now - last.at < 0.06 { return }
        lastShortcut = (key, command, now)
        control.press(key)
    }

    // MARK: Shortcuts

    /// Everything with Command, ahead of Hermit's own shortcuts while the picture has the keyboard. Quit, Hide and
    /// Minimize stay Hermit's, so there's always a way out by keyboard.
    private static let commands: [UIKeyCommand] = {
        let kept: Set<String> = ["q", "h", "m"]
        var found: [UIKeyCommand] = []
        for letter in LiveKey.shortcuts {
            // With Control as well: the Mac would take those for its own text editing keys.
            for flags in [UIKeyModifierFlags.command, [.command, .shift], [.command, .alternate], [.command, .control],
                          .control, [.control, .shift]] {
                if kept.contains(letter), [.command, [.command, .alternate], [.command, .control]].contains(flags) { continue }
                found.append(UIKeyCommand(input: letter, modifierFlags: flags, action: #selector(LiveSurfaceView.commanded)))
            }
        }
        for input in special.keys {
            for flags in [UIKeyModifierFlags.command, [.command, .shift]] {
                found.append(UIKeyCommand(input: input, modifierFlags: flags, action: #selector(LiveSurfaceView.commanded)))
            }
        }
        // Escape and Tab alone too: Escape closes a page in the Mac app, and Tab moves between its buttons.
        for input in [UIKeyCommand.inputEscape, "\t"] {
            for flags in [UIKeyModifierFlags(), .shift] {
                found.append(UIKeyCommand(input: input, modifierFlags: flags, action: #selector(LiveSurfaceView.commanded)))
            }
        }
        found.forEach { $0.wantsPriorityOverSystemBehavior = true }
        return found
    }()

    private static let special = [UIKeyCommand.inputLeftArrow: "Left", UIKeyCommand.inputRightArrow: "Right",
                                  UIKeyCommand.inputUpArrow: "Up", UIKeyCommand.inputDownArrow: "Down",
                                  UIKeyCommand.inputEscape: "Escape", "\t": "Tab", "\r": "Enter", "\u{8}": "Backspace"]

    override var keyCommands: [UIKeyCommand]? { Self.commands }

    @objc private func commanded(_ command: UIKeyCommand) {
        guard let input = command.input else { return }
        let held = LiveKey.names(command.modifierFlags)
        shortcut(Self.special[input].map { .key($0, held) } ?? LiveKey.shortcut(input, held), command: true)
    }

    // The Edit menu's own items, which a Mac sends by name.
    override func canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool {
        if [#selector(copy(_:)), #selector(cut(_:)), #selector(paste(_:)), #selector(selectAll(_:)),
            #selector(undo(_:)), #selector(redo(_:))].contains(action) { return !control.watchOnly }
        return super.canPerformAction(action, withSender: sender)
    }

    override func copy(_ sender: Any?) { shortcut(.copy, command: true) }
    override func cut(_ sender: Any?) { shortcut(.cut, command: true) }
    override func paste(_ sender: Any?) { shortcut(.paste, command: true) }
    override func selectAll(_ sender: Any?) { shortcut(.key("a", ["command"]), command: true) }
    @objc func undo(_ sender: Any?) { shortcut(.key("z", ["command"]), command: true) }
    @objc func redo(_ sender: Any?) { shortcut(.key("z", ["shift", "command"]), command: true) }
}

/// Under a live view: the keyboard's button, and the keys a phone's keyboard doesn't have.
struct LiveKeyBar<Extra: View>: View {
    let control: LiveControl
    @ViewBuilder var extra: Extra

    var body: some View {
        HStack(spacing: 4) {
            if !Device.isMac {
                button(control.typing ? "Hide the keyboard" : "Keyboard", control.typing ? "keyboard.chevron.compact.down" : "keyboard") {
                    control.typing.toggle()
                }
            }
            ScrollView(.horizontal) {
                HStack(spacing: 4) {
                    if control.typing || Device.isMac {
                        if control.place != .phone {
                            word("esc", "Escape") { control.press(.key("Escape", [])) }
                            word("tab", "Tab") { control.press(.key("Tab", [])) }
                            ForEach([("control", "control", "Control"), ("option", "option", "Option"),
                                     ("command", "command", "Command"), ("shift", "shift", "Shift")], id: \.0) { name, symbol, label in
                                let on = control.latched.contains(name)
                                button(label, symbol, on: on) {
                                    if on { control.latched.removeAll { $0 == name } } else { control.latched.append(name) }
                                }
                                .accessibilityAddTraits(on ? .isSelected : [])
                            }
                        }
                        button("Left", "arrow.left") { control.press(.key("Left", [])) }
                        button("Right", "arrow.right") { control.press(.key("Right", [])) }
                        button("Up", "arrow.up") { control.press(.key("Up", [])) }
                        button("Down", "arrow.down") { control.press(.key("Down", [])) }
                    }
                    if control.place != .phone { button("Copy what's selected", "doc.on.doc") { control.press(.copy) } }
                    // The system's own paste button: tapping it is the permission, so iOS hands over the clipboard
                    // with no prompt. On a Mac, Command-V is.
                    if !Device.isMac {
                        PasteButton(payloadType: String.self) { strings in
                            Task { @MainActor in control.paste(strings.joined(separator: "\n")) }
                        }
                        .labelStyle(.iconOnly).buttonBorderShape(.capsule).controlSize(.small).tint(Theme.fill)
                        .padding(.horizontal, 4)
                    }
                    extra
                }
            }
            .scrollIndicators(.hidden)
        }
        .font(.system(size: scaled(17), weight: .medium))
        .padding(.horizontal, 12).padding(.vertical, 6)
        .background(Theme.surfaceRaised)
    }

    private func button(_ label: String, _ symbol: String, on: Bool = false, action: @escaping () -> Void) -> some View {
        Button { Haptics.tap(); action() } label: { LiveKeyCap(on: on) { Image(systemName: symbol) } }
            .accessibilityLabel(label)
    }

    private func word(_ text: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button { Haptics.tap(); action() } label: { LiveKeyCap { Text(text).font(.system(size: scaled(15), weight: .medium)) } }
            .accessibilityLabel(label)
    }
}

struct LiveKeyCap<Label: View>: View {
    var on = false
    @ViewBuilder var label: Label

    var body: some View {
        label
            .foregroundStyle(on ? Theme.pillText : Theme.primary)
            .frame(minWidth: 42, minHeight: 40)
            .background(on ? AnyShapeStyle(Theme.pill) : AnyShapeStyle(.clear), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .contentShape(Rectangle())
    }
}

extension View {
    /// Turning an iPhone on its side, while this is open.
    func rotates() -> some View {
        onAppear { LiveRotation.opened() }.onDisappear { LiveRotation.closed() }
    }

    /// A short line over the top of a live view.
    func liveNotice(_ text: String?, top: CGFloat = 70) -> some View {
        overlay(alignment: .top) {
            if let text {
                // Solid, so it reads over a white page as well as a dark one.
                Text(text).font(.system(size: scaled(14), weight: .medium)).foregroundStyle(.white)
                    .padding(.horizontal, 16).padding(.vertical, 9)
                    .background(.black.opacity(0.82), in: Capsule())
                    .padding(.top, top)
                    .transition(.opacity)
            }
        }
    }
}

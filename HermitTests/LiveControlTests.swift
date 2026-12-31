import CoreGraphics
import Testing
import UIKit
@testable import Hermit

struct LiveControlTests {
    @Test func lettersAreTypingAndTheRestAreKeys() {
        // Left to the system, which knows the layout and the accents.
        #expect(LiveKey.pressed(.keyboardA, letter: "a", flags: []) == nil)
        #expect(LiveKey.pressed(.keyboardA, letter: "a", flags: .shift) == nil)
        #expect(LiveKey.pressed(.keyboardE, letter: "e", flags: .alternate) == nil)
        #expect(LiveKey.pressed(.keyboardReturnOrEnter, letter: "\r", flags: []) == nil)
        #expect(LiveKey.pressed(.keyboardLeftArrow, letter: "", flags: [.shift, .alternate]) == .key("Left", ["shift", "option"]))
        #expect(LiveKey.pressed(.keyboardF5, letter: "", flags: []) == .key("F5", []))
        #expect(LiveKey.pressed(.keyboardDeleteOrBackspace, letter: "", flags: .alternate) == .key("Backspace", ["option"]))
        #expect(LiveKey.pressed(.keyboardZ, letter: "z", flags: [.command, .shift]) == .key("z", ["shift", "command"]))
        #expect(LiveKey.pressed(.keyboardC, letter: "c", flags: .control) == .key("c", ["control"]))
    }

    @Test func copyCutAndPasteCarryTheClipboard() {
        #expect(LiveKey.pressed(.keyboardC, letter: "c", flags: .command) == .copy)
        #expect(LiveKey.shortcut("x", ["command"]) == .cut)
        #expect(LiveKey.shortcut("v", ["command"]) == .paste)
        // Paste and match style is the app's own.
        #expect(LiveKey.shortcut("v", ["shift", "command"]) == .key("v", ["shift", "command"]))
    }

    @Test func macHabitsWorkInTheBotBrowser() {
        #expect(LiveKey.key("Left", ["command"]).onLinux == .key("Home", []))
        #expect(LiveKey.key("Right", ["shift", "command"]).onLinux == .key("End", ["shift"]))
        #expect(LiveKey.key("Up", ["command"]).onLinux == .key("Home", ["control"]))
        #expect(LiveKey.key("Left", ["option"]).onLinux == .key("Left", ["control"]))
        #expect(LiveKey.key("a", ["command"]).onLinux == .key("a", ["command"]))
        #expect(LiveKey.text("a").onLinux == .text("a"))
    }

    @Test func theAndroidPhoneGetsItsOwnKeys() {
        #expect(LiveKey.key("Escape", []).onAndroid == "back")
        #expect(LiveKey.key("Backspace", []).onAndroid == "delete")
        #expect(LiveKey.key("a", ["command"]).onAndroid == nil)
        #expect(LiveKey.key("F5", []).onAndroid == nil)
    }

    @Test func waitingInputGathersAndKeepsItsOrder() throws {
        var queue = LiveQueue()
        queue.add(["kind": "move", "x": 0.1, "y": 0.1])
        queue.add(["kind": "move", "x": 0.2, "y": 0.2])
        queue.add(["kind": "down", "x": 0.2, "y": 0.2])
        queue.add(["kind": "move", "x": 0.3, "y": 0.3])
        queue.add(["kind": "up", "x": 0.3, "y": 0.3])
        queue.add(["kind": "text", "text": "h"])
        queue.add(["kind": "text", "text": "i"])
        queue.add(["kind": "key", "key": "Enter"])
        queue.add(["kind": "text", "text": "!"])
        queue.add(["kind": "scroll", "dx": 1.0, "dy": 2.0])
        queue.add(["kind": "scroll", "dx": 1.0, "dy": 3.0])
        #expect(queue.waiting.compactMap { $0["kind"] as? String } == ["move", "down", "move", "up", "text", "key", "text", "scroll"])
        #expect(queue.waiting[0]["x"] as? Double == 0.2)
        #expect(queue.waiting[4]["text"] as? String == "hi")
        #expect(queue.waiting[7]["dy"] as? Double == 5)
        #expect(queue.next()?["kind"] as? String == "move")
    }

    @Test func oneTabsInputNeverJoinsAnothers() {
        var queue = LiveQueue()
        queue.add(["kind": "text", "text": "a", "tab": "one"])
        queue.add(["kind": "text", "text": "b", "tab": "two"])
        #expect(queue.waiting.count == 2)
    }

    @Test func aPasteTooLongForOneRequestKeepsItsStart() {
        #expect(LiveControl.fitting("short") == "short")
        let long = String(repeating: "é", count: 100)
        #expect(LiveControl.fitting(long, bytes: 21).count == 10)
    }

    @Test func aWheelScrollsThePhoneClearOfItsEdges() {
        let down = AndroidSwipe.scrolling(at: CGPoint(x: 0.5, y: 0.1), by: CGSize(width: 0, height: -0.3))
        #expect(abs(down.from.y - 0.38) < 0.001 && abs(down.to.y - 0.08) < 0.001)
        #expect(down.from.x == 0.5 && down.to.x == 0.5)
    }
}

#if DEBUG
import Foundation

/// `HERMES_WATCH=<screen>` shows one of the watch's screens with made-up bots and no iPhone, in a debug build.
@MainActor
enum WatchPreview {
    static let isOn = ProcessInfo.processInfo.environment["HERMES_WATCH"] != nil
    static var opens: WristSummary.Need?

    static func show() -> Bool {
        guard let screen = ProcessInfo.processInfo.environment["HERMES_WATCH"] else { return false }
        func bot(_ name: String, _ shape: AvatarShape, _ color: String) -> WristSummary.Bot {
            .init(id: UUID(), name: name, shape: shape, colorHex: color)
        }
        let sales = bot("Sales", .drop, "3B80F5"), family = bot("Family", .heart, "EB4099"), research = bot("Research", .hexagon, "4DC273")
        var ready = WristSummary(state: .ready, working: [research], checked: .now, made: .now)
        let needs: [WristSummary.Need] = [
            .init(id: "1", bot: sales, kind: "approval", title: "Export the Acme deal list", prompt: "p"),
            .init(id: "2", bot: family, kind: "question", title: "Book the airport transfer for Friday?"),
            .init(id: "3", bot: research, kind: "draft", isPrivate: true),
            .init(id: "4", bot: nil, kind: "question"),
        ]
        let old = Date.now.addingTimeInterval(-12 * 60)
        let link = PhoneLink.shared
        switch screen {
        case "needs": ready.needs = needs; link.show(ready)
        case "old": ready.needs = needs.map { var need = $0; need.title = ""; return need }; ready.checked = old; link.show(ready, problem: .phone)
        case "partly": ready.missed = 2; link.show(ready)
        case "then": ready.checked = old; ready.working = []; link.show(ready, problem: .hermes)
        case "checking": link.show(nil, asking: true)
        case "phone": link.show(nil, problem: .phone)
        case "noapp": link.show(nil, problem: .noApp)
        case "locked": link.show(.init(state: .locked, made: .now))
        case "unpaired": link.show(.init(state: .unpaired, made: .now))
        case "signedout": link.show(.init(state: .signedOut, made: .now))
        case "question": ready.needs = needs; link.show(ready); opens = needs[1]
        default: ready.working = []; link.show(ready)
        }
        return true
    }
}
#endif

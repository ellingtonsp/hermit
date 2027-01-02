#if DEBUG
import Foundation

/// `HERMES_WATCH=<screen>` shows one of the watch's screens with made-up bots and no iPhone, in a debug build.
@MainActor
enum WatchPreview {
    static let isOn = ProcessInfo.processInfo.environment["HERMES_WATCH"] != nil
    static var opens: Stop?
    static var chat: WristChatReply?
    static var suggestion: String?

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
        case "question": ready.needs = needs; link.show(ready); opens = .need(needs[1])
        case "bots": ready.bots = [sales, family, research]; link.show(ready)
        case let name where name.hasPrefix("chat"):
            ready.bots = [sales, family, research]
            link.show(ready)
            opens = .chat(sales)
            var open = WristChat(bot: sales, chat: "c", lines: [
                .init(id: "1", kind: .you, text: "Where are we with the Acme deal?"),
                .init(id: "2", kind: .bot, text: "Dana accepted 60 day terms.\n\n• Contract goes out today\n• Kickoff is on the 14th", isCut: name == "chatcut"),
            ], hasEarlier: true)
            switch name {
            case "chatworking": open.lines.append(.init(id: "3", kind: .you, text: "Draft the kickoff note")); open.step = "Reading the contract"
            case "chatcard":
                open.lines.append(.init(id: "3", kind: .card, text: "Which kickoff time?", detail: "Dana is free at both.",
                                        asks: .init(mark: "m", choices: ["Tuesday at 10", "Wednesday at 2"])))
            case "chatphone": open.lines.append(.init(id: "3", kind: .card, text: "Reply to Dana", detail: "Draft ready", asks: .init(mark: "m", choices: [])))
            case "chatask": open.lines.append(.init(id: "3", kind: .bot, text: "The contract is ready. Should I send it to Dana?"))
            default: suggestion = "Draft the kickoff agenda"
            }
            chat = switch name {
            case "chatprivate": .privateChat
            case "chatold": .outdated
            case "chatunchecked": .unchecked
            default: .open(open)
            }
        default: ready.working = []; link.show(ready)
        }
        return true
    }
}
#endif

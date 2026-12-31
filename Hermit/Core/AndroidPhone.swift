import CoreGraphics
import Foundation

/// What the computer says about its Android phone: what's set up, whether it's on, and which bots may use it.
/// See docs/ANDROID-PHONE.md.
struct AndroidState: Decodable, Sendable, Equatable {
    /// Setup as it goes along: the step it's on, how far, and what stopped it.
    struct Job: Decodable, Sendable, Equatable {
        var step: String?
        var fraction: Double?
        var error: String?
    }

    var on: Bool
    var supported: Bool
    /// Why this computer can't have it, in words for people.
    var reason: String?
    /// Google's own Android tools are on the computer.
    var tools: Bool
    /// The phone has been made.
    var made: Bool
    var running: Bool
    var starting: Bool
    var bots: [String]
    /// Free space on the computer, and how much setting up takes, in bytes.
    var room: Int64
    var needs: Int64
    var job: Job?

    var ready: Bool { tools && made }
    var working: Bool { job != nil && job?.error == nil }
    var hasRoom: Bool { room >= needs }
}

/// A finger's path on the phone's picture, turned into what Android takes: a swipe from where it started to
/// where it left, as long as it took.
struct AndroidSwipe: Equatable {
    var from: CGPoint
    var to: CGPoint
    var seconds: Double

    /// Nil for a path too short to be meant, which would land as a tap nobody asked for.
    var fields: [String: any Sendable]? {
        guard hypot(to.x - from.x, to.y - from.y) > 0.01 else { return nil }
        return ["kind": "swipe", "x": Double(from.x), "y": Double(from.y), "x2": Double(to.x), "y2": Double(to.y),
                "ms": Int(min(1.5, max(0.06, seconds)) * 1000)]
    }

    /// A wheel's turn as a finger's: from where the pointer is, moved over when that would run off the edge.
    static func scrolling(at spot: CGPoint, by travel: CGSize) -> AndroidSwipe {
        func along(_ at: CGFloat, _ by: CGFloat) -> (CGFloat, CGFloat) {
            guard by != 0 else { return (at, at) }
            let by = min(0.8, max(-0.8, by))
            // Clear of the edges, where a swipe means Back or Home.
            let from = min(0.92 - max(0, by), max(0.08 - min(0, by), at))
            return (from, from + by)
        }
        let (x, y) = (along(spot.x, travel.width), along(spot.y, travel.height))
        return AndroidSwipe(from: CGPoint(x: x.0, y: y.0), to: CGPoint(x: x.1, y: y.1), seconds: 0.16)
    }
}

extension HermesAPI {
    func androidState() async throws -> AndroidState {
        try JSONDecoder().decode(AndroidState.self, from: await send(bridgeRequest("/android")))
    }

    /// `agreed` is the owner's yes to Google's terms, which its installer asks for.
    func androidSetUp(agreed: Bool) async throws -> AndroidState { try await androidPost("setup", ["agreed": agreed]) }

    func androidStart() async throws -> AndroidState { try await androidPost("start", [:]) }

    func androidStop() async throws -> AndroidState { try await androidPost("stop", [:]) }

    func androidBots(_ bots: [String]) async throws -> AndroidState { try await androidPost("bots", ["bots": bots]) }

    func androidFrame(after: Int, size: Int) async throws -> BrowserFrame? {
        try await livePicture("/android/frame?after=\(after)&size=\(size)", after: after)
    }

    private func androidPost(_ path: String, _ fields: [String: any Sendable]) async throws -> AndroidState {
        try JSONDecoder().decode(AndroidState.self, from: await browserPost("/android/" + path, fields))
    }
}

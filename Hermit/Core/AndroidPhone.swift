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

    func androidInput(_ fields: [String: any Sendable]) async throws { _ = try await browserPost("/android/input", fields) }

    func androidFrame(after: Int, size: Int) async throws -> BrowserFrame? {
        try await livePicture("/android/frame?after=\(after)&size=\(size)", after: after)
    }

    private func androidPost(_ path: String, _ fields: [String: any Sendable]) async throws -> AndroidState {
        try JSONDecoder().decode(AndroidState.self, from: await browserPost("/android/" + path, fields))
    }
}

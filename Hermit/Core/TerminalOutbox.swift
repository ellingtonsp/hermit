import Foundation
import Observation

/// Keystrokes on their way to the Mac: one request at a time, in order, with what's typed meanwhile going
/// together in the next. When one fails, everything after it is dropped until the person stops and types again.
/// Half a command with a piece missing is worse than none, and a request that timed out may have landed, so
/// nothing is ever sent again.
@MainActor @Observable
final class TerminalOutbox {
    /// Why the last keys didn't go, until some do.
    private(set) var problem: String?

    @ObservationIgnored private let send: @MainActor (Data) async throws -> Void
    @ObservationIgnored private var waiting = Data()
    @ObservationIgnored private var isSending = false
    /// The last key that was dropped, or the failure itself. Typing that carries straight on is the same command.
    @ObservationIgnored private var droppedAt: Date?
    /// How long a break in typing has to be before keys count as typed again, knowing it failed.
    static let pause: TimeInterval = 1.5

    /// The time, which tests set themselves: on a busy machine a second and a half can pass between two lines.
    @ObservationIgnored private let clock: @MainActor () -> Date

    init(clock: @escaping @MainActor () -> Date = { .now }, send: @escaping @MainActor (Data) async throws -> Void) {
        self.clock = clock
        self.send = send
    }

    func add(_ bytes: Data) {
        let now = clock()
        if let last = droppedAt {
            guard now.timeIntervalSince(last) >= Self.pause else {
                droppedAt = now
                return
            }
            droppedAt = nil
        }
        waiting.append(bytes)
        guard !isSending else { return }
        isSending = true
        Task { await drain() }
    }

    private func drain() async {
        defer { isSending = false }
        while !waiting.isEmpty {
            let batch = waiting
            waiting.removeAll()
            do {
                try await send(batch)
                if problem != nil { problem = nil }
            } catch {
                waiting.removeAll()
                droppedAt = clock()
                // A plain no from the Mac, such as the terminal being switched off, has its own words.
                problem = Delivery(error) == .refused ? AppStore.friendly(error)
                    : "Not connected. Check the last thing you typed, then type again."
            }
        }
    }

    func close() {
        waiting.removeAll()
        droppedAt = .distantFuture
    }
}

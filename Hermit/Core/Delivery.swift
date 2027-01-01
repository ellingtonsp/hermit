import Foundation

/// What became of something sent to the Mac that didn't come back with an answer. A request that never
/// connected certainly wasn't taken. One that timed out or was cut off may have been, so nothing here is sent
/// again by itself, and the words say which it was.
enum Delivery: Equatable, Sendable {
    /// It never got there.
    case notSent
    /// The Mac answered, and didn't take it.
    case refused
    /// It may have arrived: no answer came back, or one that can't be read.
    case unsure

    init(_ error: Error) {
        if let api = error as? APIError {
            // Below 500 is a plain no. A 502 or 504 can come from something in between, after passing it on.
            self = api.status < 500 ? .refused : .unsure
            return
        }
        switch (error as? URLError)?.code {
        case .notConnectedToInternet, .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed, .badURL,
             .secureConnectionFailed, .serverCertificateUntrusted, .appTransportSecurityRequiresSecureConnection:
            self = .notSent
        default:
            self = .unsure
        }
    }

    /// iOS gives an action from a notification or a Live Activity about 30 seconds, and a request's own limit is
    /// 30 too. Ending sooner leaves time to say that it failed.
    static let backgroundLimit: Double = 18

    /// Runs `work`, giving up after `seconds` as a request that timed out.
    static func within<T: Sendable>(_ seconds: Double, _ work: @escaping @Sendable () async throws -> T) async throws -> T {
        try await withThrowingTaskGroup(of: T.self) { group in
            group.addTask { try await work() }
            group.addTask {
                try await Task.sleep(for: .seconds(seconds))
                throw URLError(.timedOut)
            }
            defer { group.cancelAll() }
            guard let first = try await group.next() else { throw URLError(.timedOut) }
            return first
        }
    }
}

/// How Allow or Deny went, from a Live Activity, a widget or a notification.
enum ApprovalAnswer: Equatable, Sendable {
    case answered
    /// The Mac couldn't be asked, or didn't take it, and as far as is known the approval still waits.
    case failed(Delivery)
    /// The Mac says it isn't waiting any more: answered elsewhere, or its turn is over. `running` is whether the
    /// bot is still at work.
    case expired(running: Bool)
    /// It lists several jobs, which only the chat shows. An older Mac puts Allow beside one all the same, and
    /// Hermes refuses an Allow that doesn't say which.
    case choose

    /// What the Mac says about the approval after an answer that didn't go through.
    struct Standing: Sendable {
        let waiting: Bool
        let running: Bool
        var choosesJobs = false
    }

    static func send(_ respond: @escaping @Sendable () async throws -> Void,
                     standing: @escaping @Sendable () async throws -> Standing) async -> ApprovalAnswer {
        do {
            try await Delivery.within(Delivery.backgroundLimit, respond)
            return .answered
        } catch {
            // Someone else's answer came first. The bot most likely went on with that one.
            if (error as? APIError)?.isAlreadyAnswered == true {
                return .expired(running: (try? await Delivery.within(6, standing))?.running ?? true)
            }
            let delivery = Delivery(error)
            // Only a Mac that can be reached knows whether it still waits.
            if delivery == .notSent { return .failed(.notSent) }
            guard let now = try? await Delivery.within(6, standing) else { return .failed(delivery) }
            if now.waiting { return now.choosesJobs ? .choose : .failed(delivery) }
            return .expired(running: now.running)
        }
    }

    static func send(allow: Bool, session: String, prompt: String, generation: Int, api: HermesAPI) async -> ApprovalAnswer {
        await send({
            try await api.respondToApproval(session: session, prompt: prompt, generation: generation, choice: allow ? "once" : "deny")
        }, standing: {
            let now = try await api.controls(session: session)
            let waiting = now.pending.first { $0.promptId == prompt }
            return Standing(waiting: waiting != nil, running: now.running, choosesJobs: allow && waiting?.choosesJobs == true)
        })
    }

    /// A few words for the activity and the widget. Nil when it went through.
    @MainActor var problem: String? {
        switch self {
        case .answered: nil
        case .failed(.notSent): "Couldn't reach your \(Host.name). Try again."
        case .failed(.refused): "Your \(Host.name) didn't take that. Try again."
        case .failed(.unsure): "No answer from your \(Host.name). Try again."
        case .expired: "That approval is no longer waiting"
        case .choose: "Open the chat to choose which jobs to schedule"
        }
    }
}

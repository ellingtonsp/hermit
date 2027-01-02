import Foundation
#if !targetEnvironment(macCatalyst)
import PushKit
#endif

/// A call a bot starts: a routine set to call you, or a bot that asked to with `hermit_call`. The bridge sends
/// a VoIP push, PushKit wakes the app even when it was closed, and every one becomes an incoming call on the
/// system's call screen, as iOS requires. Answering it is a call with that bot, as if you'd called.
/// A Mac has no PushKit calls, and the simulator gets no VoIP tokens, so they never ring.
@MainActor
final class IncomingCalls: NSObject {
    static let shared = IncomingCalls()

    /// What the bridge sends.
    struct Call: Equatable {
        let id: UUID
        let profile: String
        let session: String?
        let name: String
        let reason: String
        /// The routine that rang, when one did, such as "Morning brief".
        let routine: String
        /// What the bot just wrote, such as a finished morning brief, for the call to say once it's answered.
        let said: String

        init(_ payload: [AnyHashable: Any]) {
            id = UUID()
            profile = payload["profile"] as? String ?? ""
            session = (payload["session"] as? String).flatMap { $0.isEmpty ? nil : $0 }
            name = payload["name"] as? String ?? "Hermes"
            reason = payload["reason"] as? String ?? ""
            routine = payload["routine"] as? String ?? ""
            said = RowLines.plain(payload["said"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        }

        /// The call screen has one line for who's calling, so a reason goes after the name.
        var callerName: String { reason.isEmpty ? name : "\(name): \(reason)" }

        /// What the call screen is given. With Hermit's lock on, that's Hermit calling, and not who or why.
        func shown(locked: Bool) -> (handle: String, name: String) {
            locked ? ("Hermit", "Hermit") : (name, callerName)
        }
    }

    #if !targetEnvironment(macCatalyst) && !targetEnvironment(simulator)
    private var registry: PKPushRegistry?
    #endif

    /// At launch, before anything else, so a push that woke the app is delivered.
    func start() {
        #if !targetEnvironment(macCatalyst) && !targetEnvironment(simulator)
        guard registry == nil else { return }
        let registry = PKPushRegistry(queue: .main)
        registry.delegate = self
        registry.desiredPushTypes = [.voIP]
        self.registry = registry
        #endif
    }

    /// Calls ring only devices that registered for them.
    static var isSupported: Bool {
        #if targetEnvironment(macCatalyst)
        false
        #else
        true
        #endif
    }
}

#if !targetEnvironment(macCatalyst)
extension IncomingCalls: PKPushRegistryDelegate {
    // The registry delivers on the main queue, so these run on the main actor.
    nonisolated func pushRegistry(_ registry: PKPushRegistry, didUpdate credentials: PKPushCredentials, for type: PKPushType) {
        let token = credentials.token.map { String(format: "%02x", $0) }.joined()
        MainActor.assumeIsolated {
            _ = Task { await AppStore.shared.registerCalls(token: token) }
        }
    }

    nonisolated func pushRegistry(_ registry: PKPushRegistry, didInvalidatePushTokenFor type: PKPushType) {
        MainActor.assumeIsolated {
            _ = Task { await AppStore.shared.registerCalls(token: nil) }
        }
    }

    /// iOS ends the app, and in time stops sending, unless every push is reported as a call before this returns.
    nonisolated func pushRegistry(_ registry: PKPushRegistry, didReceiveIncomingPushWith payload: PKPushPayload,
                                  for type: PKPushType, completion: @escaping () -> Void) {
        let call = Call(payload.dictionaryPayload)
        nonisolated(unsafe) let done = completion
        MainActor.assumeIsolated {
            CallSession.shared.reportIncoming(call) { done() }
        }
    }
}
#endif

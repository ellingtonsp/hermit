import Foundation

/// A call heard and spoken on the Mac, with Hermes's own speech-to-text and voice and a model the owner picks.
/// The Mac keeps the conversation; this side only sends what was said and plays what comes back.
@MainActor
final class MacCallBrain: LocalCallBrain {
    private var api: HermesAPI?
    private var call: String?

    var transcript: LiveTranscript? { nil }

    func start(_ setup: CallSetup) async throws {
        api = setup.api
        call = try await setup.api.startLocalCall(model: MacCallModel.chosen, instructions: setup.briefing,
                                                  context: setup.context, session: setup.session, status: setup.status).call
    }

    func turn(audio: Data, heard: String) async throws -> CallReply {
        guard let api, let call else { throw APIError(status: 404, message: "The call has ended") }
        return try await api.localCallTurn(call: call, audio: audio)
    }

    func update(_ text: String) async throws -> CallReply {
        guard let api, let call else { throw APIError(status: 404, message: "The call has ended") }
        return try await api.localCallSay(call: call, text: text)
    }

    func end() {
        guard let api, let call else { return }
        self.call = nil
        Task { try? await api.endLocalCall(call: call) }
    }
}

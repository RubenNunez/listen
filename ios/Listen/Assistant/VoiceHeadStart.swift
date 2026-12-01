import Foundation

/// The main request of a voice turn as routing shapes it: which model, with or without
/// web search and tools, and the exact instructions and input. Built the same way before
/// and after routing, so the two can be compared exactly.
struct VoiceMainRequest: Equatable, Sendable {
    var model: String
    var requestModel: String
    var searchesWeb: Bool
    var toolsWithheld: Bool
    var instructions: String
    var input: String
    /// The input before encoding, which a format repair resends with the rejected output.
    var fields: [String: HarnessValue]
}

/// A main request started while routing still decides. Routing keeps the request it would
/// start without a decision in most turns, so that request starts at once. Its chunks wait
/// in order until the session adopts it. When routing changes the request, the session
/// cancels this one and starts the changed request, as it did before: nothing is patched,
/// and the output of a cancelled head start is never read.
@MainActor final class VoiceHeadStart {
    let request: VoiceMainRequest
    let started: Double
    let chunks: AsyncThrowingStream<ModelChunk, Error>
    private let pump: Task<Void, Never>

    init(client: any ModelClient, request: VoiceMainRequest, maxTokens: Int, now: Double) {
        self.request = request
        started = now
        let (chunks, continuation) = AsyncThrowingStream<ModelChunk, Error>.makeStream()
        let source = client.stream(model: request.requestModel, system: request.instructions, user: request.input, maxTokens: maxTokens)
        let pump = Task {
            do {
                for try await chunk in source { continuation.yield(chunk) }
                continuation.finish()
            } catch {
                continuation.finish(throwing: error)
            }
        }
        // Whoever stops reading, by cancelling its task or leaving the loop, ends the request.
        continuation.onTermination = { _ in pump.cancel() }
        self.chunks = chunks
        self.pump = pump
    }

    func cancel() { pump.cancel() }
}

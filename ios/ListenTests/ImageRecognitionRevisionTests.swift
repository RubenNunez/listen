import Foundation
import Testing
@testable import Listen

@MainActor @Suite struct ImageRecognitionRevisions {
    private actor Provider {
        var pending = false
        private var continuation: CheckedContinuation<[WebImageResult], Never>?
        func find() async -> [WebImageResult] {
            pending = true
            return await withCheckedContinuation { continuation = $0 }
        }
        func release() {
            continuation?.resume(returning: [.init(title: "Synthetic Alps", thumbnailURL: URL(string: "https://upload.wikimedia.org/wikipedia/commons/a/test.jpg")!,
                sourceURL: URL(string: "https://commons.wikimedia.org/?curid=123")!, author: "Synthetic", license: "CC0")])
            continuation = nil
        }
    }
    private actor Model: ModelClient {
        var requests = 0
        private func asked() { requests += 1 }
        nonisolated func stream(model: String, system: String, user: String, maxTokens: Int) -> AsyncThrowingStream<ModelChunk, Error> {
            .init { continuation in
                Task {
                    await self.asked()
                    continuation.yield(.text(#"{"speech":"","calls":[{"tool":"listen.web_images","arguments":{"query":"Alpen"}}]}"#))
                    continuation.finish()
                }
            }
        }
    }
    private final class Silent: AssistantSpeechOutput {
        var began: ((ConversationResponseID) -> Void)?
        var finished: ((ConversationResponseID) -> Void)?
        var cancelled: ((ConversationResponseID) -> Void)?
        func speak(_ text: String, response: ConversationResponseID, language: Language) { Issue.record("Unexpected audio") }
        func stop() {}
    }

    @Test func aNegationRevisionOfCommittedAudioCannotPublishOldImageResults() async throws {
        let root = URL.temporaryDirectory.appending(path: "image-asr-\(UUID())")
        defer { try? FileManager.default.removeItem(at: root) }
        let store = MCPStore(file: root.appending(path: "mcp.json"), readSecret: { _ in nil }, writeSecret: { _, _ in }, deleteSecret: { _ in })
        let provider = Provider(), model = Model(), silent = Silent()
        var clock = 0.0
        var configuration = VoiceAssistantConfiguration(enabled: true)
        configuration.imageSearch = true; configuration.keepNotes = false; configuration.speakReplies = false
        let session = VoiceAssistantSession(topic: Topic(name: "Synthetic image revision"),
            system: try #require(ListenSystem.builtIns.first { $0.id == "voice-assistant" }),
            configuration: configuration, client: model, model: "synthetic", speaker: silent, toolStore: store,
            makeSpeaker: { _ in silent }, releaseOtherVoices: { _ in }, now: { clock }, imageSearch: { _ in await provider.find() })
        defer { session.stop(); Task { await provider.release() } }
        session.start(store: store)
        for _ in 0..<200 { if session.ready { break }; try await Task.sleep(for: .milliseconds(5)) }
        try #require(session.ready)
        session.heardQuiet(for: 0)
        var segment = TranscriptSegment(segmentID: 51, isFinal: false, revision: 1, voice: nil, speaker: .unknown,
            text: "Zeig Bilder von den Alpen.", startMs: 1000, endMs: 2000)
        session.receive(segment)
        clock = 1; session.heardQuiet(for: 1)
        for _ in 0..<200 { if await provider.pending { break }; try await Task.sleep(for: .milliseconds(5)) }
        try #require(await provider.pending)
        segment.text = "Zeig keine Bilder von den Alpen."; segment.revision = 2; segment.isFinal = true
        session.receive(segment)
        #expect(session.images.phase == .cancelled)
        await provider.release()
        for _ in 0..<200 { if session.state.operations.first?.state.isFinal == true { break }; try await Task.sleep(for: .milliseconds(5)) }
        #expect(session.images.results.isEmpty && session.images.phase == .cancelled)
        #expect(session.state.turns.filter { $0.status == .committed }.count == 1)
        #expect(await model.requests == 1 && session.state.operations.count == 1)
    }
}

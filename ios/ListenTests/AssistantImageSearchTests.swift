import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import Listen

@MainActor @Suite struct AssistantImageSearchTests {
    private func fixture(_ name: String = "Synthetic landscape") -> WebImageResult {
        .init(title: name, thumbnailURL: URL(string: "https://upload.wikimedia.org/wikipedia/commons/a/ab/test.png")!,
              sourceURL: URL(string: "https://commons.wikimedia.org/?curid=123")!, author: "Synthetic artist", license: "CC0")
    }
    private func request(_ query: String) -> ConversationOperationRequest {
        .init(id: .init(UUID().uuidString), capability: AssistantImageSearch.capability,
              arguments: ["query": .string(query)])
    }
    private func wait(_ test: () -> Bool) async throws {
        for _ in 0..<200 { if test() { return }; try await Task.sleep(for: .milliseconds(5)) }
        Issue.record("Synthetic image search did not settle")
    }

    @Test func savedSystemsKeepImageSearchOffUntilOwnerEnablesIt() throws {
        let saved = try JSONDecoder().decode(VoiceAssistantConfiguration.self, from: Data(#"{"enabled":true}"#.utf8))
        #expect(!saved.imageSearch)
        var enabled = saved; enabled.imageSearch = true
        #expect(try JSONDecoder().decode(VoiceAssistantConfiguration.self, from: JSONEncoder().encode(enabled)).imageSearch)
    }

    @Test func nativeSearchHasNoMCPBindingAndReportsFoundRatherThanDisplayed() async throws {
        let item = fixture()
        let search = AssistantImageSearch(search: { _ in [item] })
        let tool = search.tool(language: .de, mayPresent: { _ in true })
        #expect(tool.binding == nil && tool.client == nil && tool.standing)
        let native = try #require(tool.registered)
        let result = await native.execute(request("Alpen"))
        #expect(search.phase == .found && search.results == [item] && search.query == "Alpen")
        guard case .completed(.succeeded(let detail)) = result else { Issue.record("Expected an observed search result"); return }
        let report = try #require(SpokenReport.read(detail, failed: false, language: .de))
        #expect(report.status == .info && report.text?.contains("1 Bildtreffer") == true)
        #expect(detail.contains("not_observed") && !detail.contains("https://"))
    }

    @Test func emptySearchAndProviderFailureHaveDistinctStates() async throws {
        let empty = AssistantImageSearch(search: { _ in [] })
        let emptyTool = try #require(empty.tool(language: .de, mayPresent: { _ in true }).registered)
        _ = await emptyTool.execute(request("Unknown fictional subject"))
        #expect(empty.phase == .empty && empty.results.isEmpty)
        let failed = AssistantImageSearch(search: { _ in throw URLError(.notConnectedToInternet) })
        let failedTool = try #require(failed.tool(language: .de, mayPresent: { _ in true }).registered)
        _ = await failedTool.execute(request("Alpen"))
        #expect(failed.phase == .failed && failed.results.isEmpty)
    }

    @Test func staleOrInvalidRequestsCannotStartTheProvider() async throws {
        let search = AssistantImageSearch(search: { _ in Issue.record("Unexpected external lookup"); return [] })
        let stale = try #require(search.tool(language: .de, mayPresent: { _ in false }).registered)
        _ = await stale.execute(request("Alpen"))
        let active = try #require(search.tool(language: .de, mayPresent: { _ in true }).registered)
        _ = await active.execute(request(String(repeating: "x", count: 201)))
        _ = await active.execute(request(" \n "))
        #expect(search.phase == .idle && search.query.isEmpty)
    }

    private actor Gate {
        private var pending: [String: CheckedContinuation<[WebImageResult], Never>] = [:]
        func find(_ query: String) async -> [WebImageResult] {
            await withCheckedContinuation { pending[query] = $0 }
        }
        func release(_ query: String, results: [WebImageResult]) { pending.removeValue(forKey: query)?.resume(returning: results) }
        func has(_ query: String) -> Bool { pending[query] != nil }
    }

    @Test func anOldSearchCannotOverwriteANewerGalleryEvenIfCancellationIsIgnored() async throws {
        let gate = Gate(), item = fixture()
        let search = AssistantImageSearch(search: { await gate.find($0) })
        let native = try #require(search.tool(language: .de, mayPresent: { _ in true }).registered)
        let firstRequest = request("first"), secondRequest = request("second")
        let first = Task { await native.execute(firstRequest) }
        for _ in 0..<200 { if await gate.has("first") { break }; await Task.yield() }
        try #require(await gate.has("first"))
        search.cancel()
        let second = Task { await native.execute(secondRequest) }
        for _ in 0..<200 { if await gate.has("second") { break }; await Task.yield() }
        try #require(await gate.has("second"))
        search.invalidate(operation: firstRequest.id)
        await gate.release("first", results: [item]); _ = await first.value
        #expect(search.phase == .loading && search.query == "second" && search.results.isEmpty)
        await gate.release("second", results: [item]); _ = await second.value
        #expect(search.phase == .found && search.query == "second" && search.results == [item])
        search.invalidate(operation: secondRequest.id)
        #expect(search.phase == .cancelled && search.results.isEmpty)
        search.clear(); #expect(search.phase == .idle && search.results.isEmpty)
    }

    private actor Model: ModelClient {
        var inputs: [String] = []
        private func remember(_ input: String) { inputs.append(input) }
        nonisolated func stream(model: String, system: String, user: String, maxTokens: Int) -> AsyncThrowingStream<ModelChunk, Error> {
            .init { continuation in
                let task = Task {
                    await self.remember(user)
                    continuation.yield(.text(#"{"speech":"","calls":[{"tool":"listen.web_images","arguments":{"query":"Alpen"}}]}"#))
                    continuation.finish()
                }
                continuation.onTermination = { _ in task.cancel() }
            }
        }
    }
    private final class Silent: AssistantSpeechOutput {
        var began: ((ConversationResponseID) -> Void)?
        var finished: ((ConversationResponseID) -> Void)?
        var cancelled: ((ConversationResponseID) -> Void)?
        func speak(_ text: String, response: ConversationResponseID, language: Language) { Issue.record("Unexpected audio output") }
        func stop() {}
    }

    @Test func enabledVoiceSessionExecutesOnlyTheNativeImageLookup() async throws {
        let root = URL.temporaryDirectory.appending(path: "image-session-\(UUID())")
        defer { try? FileManager.default.removeItem(at: root) }
        let store = MCPStore(file: root.appending(path: "mcp.json"), readSecret: { _ in nil }, writeSecret: { _, _ in }, deleteSecret: { _ in })
        let model = Model(), silent = Silent(), item = fixture()
        var configuration = VoiceAssistantConfiguration(enabled: true)
        configuration.imageSearch = true; configuration.keepNotes = false; configuration.speakReplies = false
        let session = VoiceAssistantSession(topic: Topic(name: "Synthetic images"),
            system: try #require(ListenSystem.builtIns.first { $0.id == "voice-assistant" }),
            configuration: configuration, client: model, model: "synthetic", speaker: silent,
            toolStore: store, makeSpeaker: { _ in silent }, releaseOtherVoices: { _ in }, imageSearch: { _ in [item] })
        defer { session.stop() }
        session.start(store: store); try await wait { session.ready }
        #expect(session.tools.count == 1 && session.tools.first?.binding == nil)
        session.submit("Zeig mir Bilder von den Alpen.")
        try await wait { session.images.phase == .found && session.state.operations.first?.state.isFinal == true }
        #expect(session.images.results == [item] && session.pending.isEmpty)
        #expect(await model.inputs.count == 1)
        #expect(session.state.operations.count == 1 && session.state.operations.first?.request.capability == AssistantImageSearch.capability)
    }

    @Test func imageDecodingRejectsJunkAndDownsamplesRealRasterBytes() throws {
        #expect(WebImageDecoding.thumbnail(Data("not an image".utf8)) == nil)
        #expect(WebImageDecoding.thumbnail(Data(count: 2 * 1024 * 1024 + 1)) == nil)
        let context = try #require(CGContext(data: nil, width: 2000, height: 1000, bitsPerComponent: 8,
            bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        context.setFillColor(CGColor(red: 0.2, green: 0.4, blue: 0.7, alpha: 1)); context.fill(CGRect(x: 0, y: 0, width: 2000, height: 1000))
        let image = try #require(context.makeImage()), bytes = NSMutableData()
        let destination = try #require(CGImageDestinationCreateWithData(bytes, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, nil); try #require(CGImageDestinationFinalize(destination))
        let decoded = try #require(WebImageDecoding.thumbnail(bytes as Data))
        #expect(decoded.width == 1280 && decoded.height == 640)
    }

    private actor Lookups {
        var queries: [String] = []
        func add(_ query: String) { queries.append(query) }
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["LISTEN_WEB_IMAGES_NATIVE_PROBE"] == "1"), .timeLimit(.minutes(1)))
    func realModelChoosesTheEnabledNativeImageTool() async throws {
        try #require(AudioCapture.physicalInputDisabled && TalkBack.muted)
        let path = try #require(ProcessInfo.processInfo.environment["LISTEN_WEB_IMAGES_NATIVE_OUT"])
        try #require(path.contains("/runs/"))
        let model = ProcessInfo.processInfo.environment["LISTEN_WEB_IMAGES_NATIVE_MODEL"] ?? "chatgpt/gpt-6.2-sol"
        try #require(model == "chatgpt/gpt-6.2-sol")
        let root = URL.temporaryDirectory.appending(path: "image-probe-\(UUID())")
        defer { try? FileManager.default.removeItem(at: root) }
        let store = MCPStore(file: root.appending(path: "mcp.json"), readSecret: { _ in nil }, writeSecret: { _, _ in }, deleteSecret: { _ in })
        let silent = Silent(), item = fixture("Synthetic Alpine preview"), lookups = Lookups()
        var config = VoiceAssistantConfiguration(enabled: true)
        config.imageSearch = true; config.keepNotes = false; config.speakReplies = false
        config.limitModelRequests = true; config.maximumTurns = 1
        var topic = Topic(name: "Public image lookup"); topic.language = .de
        let session = VoiceAssistantSession(topic: topic,
            system: try #require(ListenSystem.builtIns.first { $0.id == "voice-assistant" }),
            configuration: config, client: ResponsesClient(), model: model, speaker: silent,
            toolStore: store, modelTimeout: .seconds(35), makeSpeaker: { _ in silent }, releaseOtherVoices: { _ in },
            imageSearch: { query in await lookups.add(query); return [item] })
        defer { session.stop() }
        session.start(store: store); try await wait { session.ready }
        session.submit("Zeig mir bitte Bilder von den Alpen.")
        let deadline = ContinuousClock.now + .seconds(40)
        while ContinuousClock.now < deadline {
            if session.failure != nil || session.images.phase == .found { break }
            try await Task.sleep(for: .milliseconds(25))
        }
        let queries = await lookups.queries
        let observed = session.images.phase == .found && queries.count == 1 && queries[0].lowercased().contains("alp")
        let report: [String: Any] = ["model": model, "input": "Zeig mir bitte Bilder von den Alpen.",
            "queries": queries, "native_tool_chosen": observed, "model_requests": session.modelRequests,
            "operation_count": session.state.operations.count, "session_failure": session.failure != nil,
            "scope": "One typed public request through the real official model adapter and native registration, with injected synthetic image metadata. No actual image transfer, microphone, ASR, TTS, playback, device or deployment."]
        try JSONSerialization.data(withJSONObject: report, options: [.sortedKeys, .prettyPrinted]).write(to: URL(fileURLWithPath: path))
        #expect(observed && session.modelRequests == 1 && session.pending.isEmpty)
    }
}

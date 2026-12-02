import Foundation
import Testing
@testable import Listen

@MainActor @Suite(.serialized) struct HeadStartIndependentReviewTests {
    private actor Answers: ModelClient {
        var requests = 0
        var holding = false
        var cancellations = 0
        var cost = 0.2
        var proposeTool = false
        func enableToolProposal() { proposeTool = true }
        private var pending: [AsyncThrowingStream<ModelChunk, Error>.Continuation] = []
        func hold() { holding = true }
        nonisolated func stream(model: String, system: String, user: String, maxTokens: Int) -> AsyncThrowingStream<ModelChunk, Error> {
            AsyncThrowingStream { c in
                c.onTermination = { reason in if case .cancelled = reason { Task { await self.cancelled() } } }
                Task { await self.answer(model: model, system: system, user: user, c: c) }
            }
        }
        private func cancelled() { cancellations += 1 }
        private func answer(model: String, system: String, user: String, c: AsyncThrowingStream<ModelChunk, Error>.Continuation) {
            requests += 1
            if holding { pending.append(c); return }
            let text: String
            if system.hasPrefix(VoiceWorkPlan.instructions) {
                text = #"""
                ["answer","sol","Explain synthetic fact alpha",[],[],[]]
                ["answer","sol","Explain synthetic fact beta",[],[],[]]
                ["answer","sol","Explain synthetic fact gamma",[],[],[]]
                """#
            } else if let input = try? JSONDecoder().decode(HarnessValue.self, from: Data(user.utf8)), input.object?["assignment"] != nil {
                text = #"{"calls":[],"speech":"A synthetic worker answer."}"#
            } else if let input = try? JSONDecoder().decode(HarnessValue.self, from: Data(user.utf8)),
                      case .array(let tools) = input.object?["tools"], !tools.isEmpty {
                text = proposeTool && !model.contains("luna")
                    ? #"{"calls":[{"tool":"synthetic.toggle","arguments":{"on":true}}],"speech":""}"#
                    : #"{"calls":[],"speech":"A synthetic answer without an action."}"#
            } else { text = "A synthetic answer number \(requests)." }
            c.yield(.text(text)); c.yield(.usage(.init(input: 10, output: 5))); c.yield(.cost(cost)); c.finish()
        }
    }
    private actor Routing: ModelClient {
        var tier = "sol", multiple = false, holding = false
        private var pending: [(String, AsyncThrowingStream<ModelChunk, Error>.Continuation)] = []
        var waiting: Bool { !pending.isEmpty }
        func configure(tier: String = "sol", multiple: Bool = false, hold: Bool = false) { self.tier = tier; self.multiple = multiple; holding = hold }
        nonisolated func stream(model: String, system: String, user: String, maxTokens: Int) -> AsyncThrowingStream<ModelChunk, Error> {
            AsyncThrowingStream { c in Task { await self.answer(system, c) } }
        }
        private func answer(_ system: String, _ c: AsyncThrowingStream<ModelChunk, Error>.Continuation) {
            if holding { pending.append((system,c)); return }; emit(system,c)
        }
        private func emit(_ system: String, _ c: AsyncThrowingStream<ModelChunk, Error>.Continuation) {
            guard let questions = try? JSONSerialization.jsonObject(with: Data(system.utf8)) as? [String: [String: Any]] else { c.finish(throwing: MCPFailure.invalidResponse); return }
            var result: [String: Any] = [:]
            for (key,q) in questions {
                guard let criteria = q["criteria"] as? [String: String] else { continue }
                let choice = switch key {
                case "complexity": tier
                case "task_shape": multiple ? "multiple" : "single"
                case "task_relation": multiple ? "independent" : "cohesive"
                case "web_in_turn", "tools_in_turn": "needed"
                case "early_action": "defer"
                default: "none"
                }
                result[key] = ["type":"choice", "choice":choice, "confidence":1, "probabilities":criteria.mapValues { _ in 0 }.merging([choice:1]) { _,b in b }]
            }
            c.yield(.text(String(decoding: try! JSONSerialization.data(withJSONObject: ["answers":result]), as: UTF8.self)));c.finish()
        }
        func release(tier: String) { self.tier = tier; holding = false; for (s,c) in pending { emit(s,c) }; pending = [] }
    }
    @MainActor private final class Silent: AssistantPlaybackReporting, AssistantSpeechFailureReporting {
        var failed: ((ConversationResponseID)->Void)?, playoutChanged: ((ConversationResponseID,Bool)->Void)?
        var began: ((ConversationResponseID)->Void)?, finished: ((ConversationResponseID)->Void)?, cancelled: ((ConversationResponseID)->Void)?
        func speak(_ text: String, response: ConversationResponseID, language: Language) {}
        func stop() {}
    }
    private func make(_ answer: Answers, _ routing: Routing, limit: Int? = nil) -> VoiceAssistantSession {
        var c = VoiceAssistantConfiguration(enabled: true)
        c.adaptiveRouting = true;c.simpleModel = "synthetic-luna";c.speakReplies = false;c.keepNotes = false;c.parallelOpening = false;c.prepareFollowups = false
        if let limit { c.limitModelRequests = true;c.maximumTurns = limit }
        return .init(topic: Topic(name:"Synthetic independent review"), system: ListenSystem.builtIns.first { $0.id == "voice-assistant" }!, configuration:c, client:answer, model:"synthetic-sol", speaker:Silent(), openingReviewer:routing)
    }
    private func wait(_ condition: () async -> Bool) async throws {
        for _ in 0..<500 { if await condition() { return };try await Task.sleep(for:.milliseconds(5)) }
        throw MCPFailure.unavailable
    }
    private func warm(_ session: VoiceAssistantSession, _ answer: Answers) async throws {
        session.start();try await wait { session.ready };session.submit("Explain one synthetic warmup fact in a sentence.")
        try await wait { let n = await answer.requests;return n == 1 && !session.thinking }
    }
    @Test func discardedHeadStartKeepsProviderReportedCostAndUsage() async throws {
        let a = Answers(),r = Routing();let s = make(a,r);defer { s.stop() }
        var events: [(String,[String:Any])] = [];s.record = { events.append(($0,$1)) }
        try await warm(s,a);await r.configure(hold:true);s.submit("Explain a second synthetic fact in one sentence.")
        try await wait { let n = await a.requests, pending = await r.waiting;return n == 2 && pending }
        await r.release(tier:"luna");try await wait { !s.thinking }
        #expect(abs(s.reportedCostUSD - 0.6) < 0.00001, "all three reported provider costs must count, including the discarded request")
        let discarded = events.first { $0.0 == "usage" && $0.1["outcome"] as? String == "superseded_by_routing" }?.1
        #expect(discarded?["input_tokens"] as? Int == 10 && discarded?["output_tokens"] as? Int == 5)
    }
    @Test func replacedRequestsHaveDistinctTraceIdentities() async throws {
        let a = Answers(),r = Routing();let s = make(a,r);defer { s.stop() }
        var ids: [String] = [];s.record = { kind,data in if kind == "model_request",let id = data["request_id"] as? String { ids.append(id) } }
        try await warm(s,a);await r.configure(hold:true);s.submit("Explain a second synthetic fact in one sentence.")
        try await wait { let n = await a.requests,pending = await r.waiting;return n == 2 && pending };await r.release(tier:"luna");try await wait { !s.thinking }
        #expect(ids.count == 5 && Set(ids).count == 5, "an early request and its replacement are different provider requests")
    }
    @Test func decomposedWorkCannotReuseAnAlreadyConsumedMainReservation() async throws {
        let a = Answers(),r = Routing();let s = make(a,r,limit:7);defer { s.stop() }
        var peak = 0, accepted = false;s.record = { kind,data in peak = max(peak,s.modelRequests);if kind == "voice_task_plan",data["state"] as? String == "accepted" { accepted = true } }
        try await warm(s,a);await r.configure(multiple:true);s.submit("Explain three independent synthetic facts as separate useful answers.")
        try await wait { !s.thinking }
        #expect(peak <= 7, "reservations count toward the owner's configured limit")
        #expect(!accepted, "three workers cannot fit after warmup, speculative main, routing and decomposition consumed five requests")
    }
    @Test func stoppingDuringRoutingCancelsTheUnadoptedProvider() async throws {
        let a = Answers(),r = Routing();let s = make(a,r);defer { s.stop() }
        try await warm(s,a);await a.hold();await r.configure(hold:true);s.submit("Explain another synthetic fact while routing waits.")
        try await wait { let n = await a.requests,pending = await r.waiting;return n == 2 && pending };s.stop()
        try await wait { await a.cancellations >= 1 }
        #expect(!s.active && s.pending.isEmpty)
    }
    private actor Wire {
        var calls = 0
        func send(_ request: URLRequest, id: String?) throws -> MCPHTTPResponse {
            let body = try JSONDecoder().decode(HarnessValue.self, from: request.httpBody!).object!
            let result: HarnessValue
            switch body["method"]?.string {
            case "initialize": result = .object(["protocolVersion": .string("2025-11-25"), "capabilities": .object(["tools": .object([:])])])
            case "notifications/initialized": return .init(status: 202, headers: [:], data: Data())
            case "tools/list": result = .object(["tools": .array([.object([
                "name": .string("set_toggle"), "description": .string("Set an explicitly synthetic toggle."),
                "inputSchema": .object(["type": .string("object"), "properties": .object(["on": .object(["type": .string("boolean")])]),
                    "required": .array([.string("on")]), "additionalProperties": .bool(false)])])])])
            case "tools/call":
                calls += 1
                result = .object(["content": .array([.object(["type": .string("text"), "text": .string("Synthetic toggle acknowledged.")])]), "isError": .bool(false)])
            default: throw MCPFailure.invalidResponse
            }
            return .init(status: 200, headers: [:], data: try JSONEncoder().encode(HarnessValue.object([
                "jsonrpc": .string("2.0"), "id": .string(id!), "result": result])))
        }
    }
    @Test func discardedProposalNeverReachesTheGatewayAndAdoptedProposalStillNeedsApproval() async throws {
        let a = Answers(), r = Routing(), wire = Wire()
        let store = MCPStore(file: FileManager.default.temporaryDirectory.appending(path: "head-start-review-\(UUID())/mcp.json"),
            readSecret: { _ in nil }, writeSecret: { _, _ in }, deleteSecret: { _ in },
            makeClient: { binding, _ in try MCPClient(endpoint: binding.endpoint, revision: binding.revision,
                exchange: { try await wire.send($0, id: $1) }) })
        try store.save(.init(name: "Synthetic only", endpoint: URL(string: "https://synthetic.invalid/mcp")!,
            permissions: [.init(id: "synthetic.toggle", tool: "set_toggle", withoutConfirmation: false)]))
        var c = VoiceAssistantConfiguration(enabled: true, toolIDs: ["synthetic.toggle"])
        c.adaptiveRouting = true; c.simpleModel = "synthetic-luna"; c.speakReplies = false
        c.keepNotes = false; c.parallelOpening = false; c.prepareFollowups = false
        let s = VoiceAssistantSession(topic: Topic(name: "Synthetic gateway review"), system: ListenSystem.builtIns.first { $0.id == "voice-assistant" }!,
            configuration: c, client: a, model: "synthetic-sol", speaker: Silent(), toolStore: store, openingReviewer: r)
        defer { s.stop() }
        try await warm(s, a)
        await a.enableToolProposal(); await r.configure(hold: true)
        s.submit("Set the selected synthetic toggle on, please.")
        try await wait { let n = await a.requests, pending = await r.waiting; return n == 2 && pending }
        #expect(s.pending.isEmpty && s.state.operations.isEmpty)
        #expect(await wire.calls == 0)
        await r.release(tier: "luna"); try await wait { !s.thinking }
        #expect(s.pending.isEmpty && s.state.operations.isEmpty)
        #expect(await wire.calls == 0)
        await r.configure(tier: "sol")
        s.submit("Now set the selected synthetic toggle on, please.")
        try await wait { s.pending.count == 1 }
        #expect(await wire.calls == 0)
        s.decide(s.pending[0], allow: true)
        try await wait { await wire.calls == 1 }
        #expect(await wire.calls == 1)
    }

}

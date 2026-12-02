import Foundation
import Testing
@testable import Listen

/// The main request starts alongside routing and is kept when routing keeps it (#56).
@MainActor @Suite struct VoiceHeadStartTests {
    /// Answers every request with a numbered text, or holds it until released.
    private actor Answers: ModelClient {
        var requests: [String] = []
        var cancelled = 0
        var holding = false
        private var held: [(AsyncThrowingStream<ModelChunk, Error>.Continuation, String)] = []
        func hold(_ value: Bool) { holding = value }
        nonisolated func stream(model: String, system: String, user: String, maxTokens: Int) -> AsyncThrowingStream<ModelChunk, Error> {
            AsyncThrowingStream { continuation in
                continuation.onTermination = { reason in
                    if case .cancelled = reason { Task { await self.noteCancelled() } }
                }
                Task { await self.answer(model, continuation) }
            }
        }
        private func noteCancelled() { cancelled += 1 }
        private func answer(_ model: String, _ continuation: AsyncThrowingStream<ModelChunk, Error>.Continuation) {
            requests.append(model)
            let text = "Synthetic answer \(requests.count) from \(model)."
            if holding { held.append((continuation, text)) } else { continuation.yield(.text(text)); continuation.finish() }
        }
        func release() {
            for (continuation, text) in held { continuation.yield(.text(text)); continuation.finish() }
            held = []
        }
    }

    /// A routing reviewer: every question gets one confident choice, now or when released.
    private actor Routing: ModelClient {
        var tier = "sol"
        var cost: Double?
        var holding = false
        var waiting: Int { held.count }
        private var held: [(AsyncThrowingStream<ModelChunk, Error>.Continuation, String)] = []
        func configure(tier: String = "sol", cost: Double? = nil, hold: Bool = false) { self.tier = tier; self.cost = cost; holding = hold }
        nonisolated func stream(model: String, system: String, user: String, maxTokens: Int) -> AsyncThrowingStream<ModelChunk, Error> {
            AsyncThrowingStream { continuation in Task { await self.answer(system, continuation) } }
        }
        private func answer(_ system: String, _ continuation: AsyncThrowingStream<ModelChunk, Error>.Continuation) {
            if holding { held.append((continuation, system)) } else { emit(system, continuation) }
        }
        func release(tier: String) {
            self.tier = tier; holding = false
            for (continuation, system) in held { emit(system, continuation) }
            held = []
        }
        private func emit(_ system: String, _ continuation: AsyncThrowingStream<ModelChunk, Error>.Continuation) {
            guard let questions = (try? JSONSerialization.jsonObject(with: Data(system.utf8))) as? [String: [String: Any]] else {
                continuation.finish(throwing: MCPFailure.invalidResponse); return
            }
            var answers: [String: Any] = [:]
            for (key, question) in questions {
                guard let criteria = question["criteria"] as? [String: String] else { continue }
                let chosen = switch key {
                case "complexity": tier
                case "task_shape": "single"
                case "task_relation": "cohesive"
                case "early_action": "defer"
                case "web_in_turn", "tools_in_turn": "needed"
                default: "none"
                }
                answers[key] = ["type": "choice", "choice": chosen, "confidence": 1,
                                "probabilities": criteria.mapValues { _ in 0 }.merging([chosen: 1]) { _, new in new }]
            }
            continuation.yield(.text(String(decoding: (try? JSONSerialization.data(withJSONObject: ["answers": answers])) ?? Data(), as: UTF8.self)))
            if let cost { continuation.yield(.cost(cost)) }
            continuation.finish()
        }
    }

    @MainActor private final class Silent: AssistantPlaybackReporting, AssistantSpeechFailureReporting {
        var failed: ((ConversationResponseID) -> Void)?
        var playoutChanged: ((ConversationResponseID, Bool) -> Void)?
        var began: ((ConversationResponseID) -> Void)?
        var finished: ((ConversationResponseID) -> Void)?
        var cancelled: ((ConversationResponseID) -> Void)?
        func speak(_ text: String, response: ConversationResponseID, language: Language) { began?(response) }
        func stop() {}
    }

    private func session(_ answers: Answers, _ routing: Routing, budget: Double = .greatestFiniteMagnitude,
                         limit: Int? = nil) -> VoiceAssistantSession {
        var config = VoiceAssistantConfiguration(enabled: true)
        config.adaptiveRouting = true; config.simpleModel = "synthetic-luna"
        config.speakReplies = false; config.keepNotes = false
        if let limit { config.limitModelRequests = true; config.maximumTurns = limit }
        return VoiceAssistantSession(topic: Topic(name: "Synthetic head start"), system: ListenSystem.builtIns.first { $0.id == "voice-assistant" }!,
            configuration: config, client: answers, model: "synthetic-sol", speaker: Silent(), budgetUSD: budget, openingReviewer: routing)
    }

    private func wait(_ condition: () async -> Bool) async throws {
        for _ in 0..<400 { if await condition() { return }; try await Task.sleep(for: .milliseconds(5)) }
        Issue.record("condition not reached")
    }

    /// One turn routed and answered, so the session knows what a routing reply costs.
    private func firstTurn(_ session: VoiceAssistantSession, _ answers: Answers) async throws {
        session.start(); try await wait { session.ready }
        session.submit("Explain the first synthetic question in a sentence.")
        try await wait { let count = await answers.requests.count; return count == 1 && !session.thinking }
    }

    @Test func aKeptDecisionLetsTheAnswerStartBeforeRoutingReplies() async throws {
        let answers = Answers(), routing = Routing()
        let session = session(answers, routing)
        defer { session.stop() }
        var events: [(String, [String: Any])] = []; session.record = { events.append(($0, $1)) }
        try await firstTurn(session, answers)
        await routing.configure(hold: true)
        session.submit("Explain the second synthetic question in a sentence.")
        try await wait { let waiting = await routing.waiting, count = await answers.requests.count; return waiting == 1 && count == 2 }
        #expect(session.thinking, "the answer is already requested while routing still decides")
        await routing.release(tier: "sol")
        try await wait { !session.thinking }
        let requests = await answers.requests, cancelled = await answers.cancelled
        #expect(requests == ["synthetic-sol", "synthetic-sol"] && cancelled == 0)
        #expect(session.lastReply == "Synthetic answer 2 from synthetic-sol.")
        #expect(events.contains { $0.0 == "voice_route" && $0.1["state"] as? String == "main_request_kept" })
        #expect(session.modelRequests == 4, "two routing replies and two answers, none more")
    }

    @Test func aChangedDecisionReplacesTheHeadStartWhoseTextIsNeverUsed() async throws {
        let answers = Answers(), routing = Routing()
        let session = session(answers, routing)
        defer { session.stop() }
        var events: [(String, [String: Any])] = []; session.record = { events.append(($0, $1)) }
        try await firstTurn(session, answers)
        await routing.configure(hold: true); await answers.hold(true)
        session.submit("Hello there, how are you today?")
        try await wait { let waiting = await routing.waiting, count = await answers.requests.count; return waiting == 1 && count == 2 }
        await answers.hold(false)
        await routing.release(tier: "luna")
        try await wait { !session.thinking }
        await answers.release() // The cancelled head start may still try to answer; nobody reads it.
        try await Task.sleep(for: .milliseconds(30))
        #expect(await answers.requests == ["synthetic-sol", "synthetic-sol", "synthetic-luna"])
        try await wait { await answers.cancelled == 1 }
        #expect(session.lastReply == "Synthetic answer 3 from synthetic-luna.")
        #expect(events.filter { $0.0 == "usage" && $0.1["outcome"] as? String == "superseded_by_routing" }.count == 1)
        #expect(events.contains { $0.0 == "voice_route" && $0.1["state"] as? String == "main_request_replaced" })

        // After a changed decision the next answer waits for routing again …
        await routing.configure(hold: true)
        session.submit("Explain the third synthetic question in a sentence.")
        try await wait { await routing.waiting == 1 }
        try await Task.sleep(for: .milliseconds(30))
        #expect(await answers.requests.count == 3)
        await routing.release(tier: "sol")
        try await wait { let count = await answers.requests.count; return count == 4 && !session.thinking }
        // … and after a kept one it starts alongside routing once more.
        await routing.configure(hold: true)
        session.submit("Explain the fourth synthetic question in a sentence.")
        try await wait { let waiting = await routing.waiting, count = await answers.requests.count; return waiting == 1 && count == 5 }
        await routing.release(tier: "sol")
        try await wait { !session.thinking }
        #expect(await answers.requests.count == 5)
        #expect(session.lastReply == "Synthetic answer 5 from synthetic-sol.")
    }

    @Test func noHeadStartBeforeTheFirstRoutingReplyOrWithoutRoomOrBudget() async throws {
        // First turn: what a routing reply costs is not known yet.
        do {
            let answers = Answers(), routing = Routing()
            let session = session(answers, routing)
            defer { session.stop() }
            await routing.configure(hold: true)
            session.start(); try await wait { session.ready }
            session.submit("Explain the first synthetic question in a sentence.")
            try await wait { await routing.waiting == 1 }
            try await Task.sleep(for: .milliseconds(30))
            #expect(await answers.requests.isEmpty)
            await routing.release(tier: "sol")
            try await wait { await answers.requests.count == 1 }
        }
        // Request limit: no room for routing plus a possible replacement.
        do {
            let answers = Answers(), routing = Routing()
            let session = session(answers, routing, limit: 4)
            defer { session.stop() }
            try await firstTurn(session, answers)
            await routing.configure(hold: true)
            session.submit("Explain the second synthetic question in a sentence.")
            try await wait { await routing.waiting == 1 }
            try await Task.sleep(for: .milliseconds(30))
            #expect(await answers.requests.count == 1)
            await routing.release(tier: "sol")
            try await wait { await answers.requests.count == 2 }
        }
        // Budget: the next routing reply would exhaust it, so no answer may start before it.
        do {
            let answers = Answers(), routing = Routing()
            await routing.configure(cost: 0.3)
            let session = session(answers, routing, budget: 0.5)
            defer { session.stop() }
            try await firstTurn(session, answers)
            session.submit("Explain the second synthetic question in a sentence.")
            try await wait { !session.thinking && session.failure != nil }
            let requests = await answers.requests, cancelled = await answers.cancelled
            #expect(requests.count == 1 && cancelled == 0)
        }
    }
}

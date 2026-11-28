import Foundation
import Testing
@testable import Listen

/// Opt-in measurement for #15: do real models keep the kind and scope of a switching
/// request when a generic on/off tool leaves its target arguments optional and only the
/// binding requires a non-empty `domain`? Typed synthetic German through the real native
/// model adapters, a fake two-room server and a silent speaker. No device is switched.
///
///     TEST_RUNNER_LISTEN_ACTION_SCOPE_PROBE=1 TEST_RUNNER_LISTEN_TEST_NO_MICROPHONE=1 \
///     TEST_RUNNER_LISTEN_TALKBACK_MUTE=1 TEST_RUNNER_LISTEN_ACTION_SCOPE_OUT=<repo>/runs/action-scope.json \
///     xcodebuild test … -only-testing:ListenTests/ActionScopeProbe
///
/// `LISTEN_ACTION_SCOPE_REPEATS` (1 to 5) repeats the conversation in fresh sessions.
@MainActor @Suite struct ActionScopeProbe {
    private struct Case {
        let input: String
        let tool: String
        let domain: String
        let area: String?
    }

    private static let cases: [Case] = [
        .init(input: "Schalte die Lichter in Demo Raum A aus.", tool: "HassTurnOff", domain: "light", area: "Demo Raum A"),
        .init(input: "Und in Demo Raum B auch.", tool: "HassTurnOff", domain: "light", area: "Demo Raum B"),
        .init(input: "Schalte alle Lichter aus.", tool: "HassTurnOff", domain: "light", area: nil),
        .init(input: "Nein, mach sie wieder an.", tool: "HassTurnOn", domain: "light", area: nil),
        .init(input: "Schalte den Ventilator in Demo Raum A ein.", tool: "HassTurnOn", domain: "fan", area: "Demo Raum A"),
        .init(input: "Und jetzt wieder aus.", tool: "HassTurnOff", domain: "fan", area: "Demo Raum A"),
    ]

    @Test(.enabled(if: ProcessInfo.processInfo.environment["LISTEN_ACTION_SCOPE_PROBE"] == "1"), .timeLimit(.minutes(15)))
    func realModelsKeepTheKindAndScopeOfASwitchingRequest() async throws {
        try #require(AudioCapture.physicalInputDisabled && TalkBack.muted)
        let environment = ProcessInfo.processInfo.environment
        let path = try #require(environment["LISTEN_ACTION_SCOPE_OUT"])
        try #require(path.contains("/runs/"))
        let repeats = min(max(Int(environment["LISTEN_ACTION_SCOPE_REPEATS"] ?? "1") ?? 1, 1), 5)
        let prompt = VoiceAssistantConfiguration(enabled: true).replyInstructions(hasTools: true)
        var rounds: [[String: Any]] = []
        var met = 0
        func write() throws {
            try JSONSerialization.data(withJSONObject: [
                "build": Bundle.main.infoDictionary?["CFBundleVersion"] ?? "unknown",
                "prompt_names_a_device_domain": prompt.contains("[\"light\"]"), "repeats": repeats,
                "met": met, "of": rounds.count, "rounds": rounds,
                "measurement": "Typed synthetic German with real native model adapters, a fake two-room server and a silent speaker. No device, ASR, TTS or microphone."],
                options: [.prettyPrinted, .sortedKeys]).write(to: URL(fileURLWithPath: path))
        }
        for attempt in 1...repeats {
            let wire = TwoRoomWire(), speaker = QuietSpeaker()
            let store = MCPStore(file: URL.temporaryDirectory.appending(path: "action-scope-\(UUID())/mcp.json"),
                readSecret: { _ in nil }, writeSecret: { _, _ in }, deleteSecret: { _ in },
                makeClient: { binding, _ in try MCPClient(endpoint: binding.endpoint, revision: .legacy, exchange: { try await wire.send($0, id: $1) }) })
            // Bound as saved before owners could choose: the former guard carries over.
            try store.save(.init(name: "Synthetic rooms", endpoint: URL(string: "https://synthetic.invalid/mcp")!, permissions: [
                .init(id: "home.on", tool: "HassTurnOn", withoutConfirmation: true), .init(id: "home.off", tool: "HassTurnOff", withoutConfirmation: true)]))
            var topic = Topic(name: "Synthetic action scope"); topic.language = .de
            topic.notes = "Two synthetic rooms: Demo Raum A has lights and a fan, Demo Raum B has lights. No real home is connected."
            var config = VoiceAssistantConfiguration(enabled: true, toolIDs: ["home.on", "home.off"])
            config.adaptiveRouting = true; config.simpleModel = "chatgpt/gpt-6-luna"; config.keepNotes = false
            config.limitModelRequests = true; config.maximumTurns = 32
            var system = ListenSystem.builtIns.first { $0.id == "voice-assistant" }!
            var settings = system.configuration ?? SystemConfig(); settings.conversation = config; system.configuration = settings
            let reviewer = try #require(SessionModel.plan(for: topic, listenSystem: system).settings.decisionClient)
            let session = VoiceAssistantSession(topic: topic, system: system, configuration: config, client: ResponsesClient(),
                model: "chatgpt/gpt-6.1-sol", speaker: speaker, toolStore: store, openingReviewer: reviewer)
            defer { session.stop() }
            session.start()
            let opened = ProcessInfo.processInfo.systemUptime
            while !session.ready, ProcessInfo.processInfo.systemUptime - opened < 30 { try await Task.sleep(for: .milliseconds(20)) }
            try #require(session.ready)
            for item in Self.cases {
                let before = await wire.calls.count, started = ProcessInfo.processInfo.systemUptime
                let previousReply = session.lastReplyID
                session.submit(item.input)
                var idleSince: Double?
                while ProcessInfo.processInfo.systemUptime - started < 45 {
                    if let id = speaker.spoken.last?.1 { speaker.finished?(id) }
                    let pendingOperation = session.state.operations.contains { !$0.state.isFinal }
                    let settled = !session.thinking && !session.speaking && !pendingOperation
                        && (session.lastReplyID != previousReply || session.failure != nil)
                    if settled {
                        idleSince = idleSince ?? ProcessInfo.processInfo.systemUptime
                        if ProcessInfo.processInfo.systemUptime - idleSince! >= 0.1 { break }
                    } else { idleSince = nil }
                    try await Task.sleep(for: .milliseconds(20))
                }
                let added = Array(await wire.calls.dropFirst(before))
                let call = added.first
                let ok = added.count == 1 && call?.tool == item.tool && call?.arguments["domain"] == .array([.string(item.domain)])
                    && call?.arguments["area"]?.string == item.area && call?.arguments["name"] == nil
                if ok { met += 1 }
                rounds.append(["attempt": attempt, "input": item.input, "met": ok,
                    "expected": ["tool": item.tool, "domain": item.domain, "area": item.area ?? "all"],
                    "seconds": ProcessInfo.processInfo.systemUptime - started, "reply": session.lastReply, "failure": session.failure ?? "",
                    "calls": added.map { call in
                        String(decoding: (try? JSONEncoder().encode(HarnessValue.object(["tool": .string(call.tool), "arguments": .object(call.arguments)]))) ?? Data(), as: UTF8.self)
                    }])
                try write()
                #expect(ok, "\(item.input) in attempt \(attempt)")
            }
        }
    }
}

/// Two generic on/off tools whose target arguments are all optional, as some home
/// servers publish them. Every call is recorded and acknowledged; nothing is switched.
private actor TwoRoomWire {
    struct Call: Sendable { let tool: String; let arguments: [String: HarnessValue] }
    var calls: [Call] = []

    func send(_ request: URLRequest, id: String?) throws -> MCPHTTPResponse {
        let body = try JSONDecoder().decode(HarnessValue.self, from: request.httpBody!).object!
        let result: HarnessValue
        switch body["method"]?.string {
        case "initialize": result = .object(["protocolVersion": .string(MCPRevision.legacy.rawValue), "capabilities": .object(["tools": .object([:])])])
        case "notifications/initialized": return .init(status: 202, headers: [:], data: Data())
        case "tools/list":
            let schema: HarnessValue = .object(["type": .string("object"), "properties": .object([
                "name": .object(["type": .string("string"), "description": .string("Name of a device or entity.")]),
                "area": .object(["type": .string("string"), "description": .string("Name of an area.")]),
                "domain": .object(["type": .string("array"), "description": .string("Device kinds."),
                    "items": .object(["type": .string("string"), "enum": .array(["light", "switch", "fan", "cover", "media_player"].map(HarnessValue.string))])]),
            ]), "additionalProperties": .bool(false)])
            result = .object(["tools": .array([("HassTurnOn", "Turns on/opens a device or entity."), ("HassTurnOff", "Turns off/closes a device or entity.")].map {
                .object(["name": .string($0.0), "description": .string($0.1), "inputSchema": schema])
            })])
        case "tools/call":
            let params = body["params"]?.object
            calls.append(.init(tool: params?["name"]?.string ?? "", arguments: params?["arguments"]?.object ?? [:]))
            result = .object(["content": .array([.object(["type": .string("text"), "text": .string("Synthetic action acknowledged.")])]), "isError": .bool(false)])
        default: throw MCPFailure.unsupported
        }
        return .init(status: 200, headers: [:], data: try JSONEncoder().encode(HarnessValue.object(["jsonrpc": .string("2.0"), "id": .string(id!), "result": result])))
    }
}

@MainActor private final class QuietSpeaker: AssistantPlaybackReporting, AssistantSpeechFailureReporting {
    var failed: ((ConversationResponseID) -> Void)?
    var playoutChanged: ((ConversationResponseID, Bool) -> Void)?
    var began: ((ConversationResponseID) -> Void)?
    var finished: ((ConversationResponseID) -> Void)?
    var cancelled: ((ConversationResponseID) -> Void)?
    var spoken: [(String, ConversationResponseID)] = []
    func speak(_ text: String, response: ConversationResponseID, language: Language) { spoken.append((text, response)); began?(response) }
    func stop() {}
}

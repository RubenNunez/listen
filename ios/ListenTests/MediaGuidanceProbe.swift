import Foundation
import Testing
@testable import Listen

/// Opt-in measurement for #15: do a media server's own MCP `instructions` carry its
/// conversation rules, with or without the matching sentences in Listen's prompts?
/// Typed synthetic German through the real native model adapters, a fake media library
/// and a silent speaker. No device, microphone, speech recognition or voice output.
///
///     TEST_RUNNER_LISTEN_MEDIA_GUIDANCE_PROBE=1 TEST_RUNNER_LISTEN_TEST_NO_MICROPHONE=1 \
///     TEST_RUNNER_LISTEN_TALKBACK_MUTE=1 TEST_RUNNER_LISTEN_MEDIA_GUIDANCE_OUT=<repo>/runs/media-guidance.json \
///     xcodebuild test … -only-testing:ListenTests/MediaGuidanceProbe
///
/// `LISTEN_MEDIA_GUIDANCE_SERVER=none` leaves the server's instructions out.
/// `LISTEN_MEDIA_GUIDANCE_REPEATS` (1 to 5) repeats the conversation in fresh sessions.
/// The result says whether this build's prompts still contain media rules, so runs from
/// two branches can be compared.
@MainActor @Suite struct MediaGuidanceProbe {
    /// The synthetic server's own rules, written the way a media server would state them.
    static let serverInstructions = """
    Synthetic demo library. Use play_episode for playback requests.
    A recommendation or a question about what to watch does not authorize playback; play only on an explicit play request.
    'Irgendeine Folge' or 'any episode' without a season sets episode_selection=random and any_season=true; never narrow it to one season.
    An explicit language request is strict: pass its code as audio_language, never auto.
    An offered alternative, such as another audio language, is played only after the user explicitly accepts it, and then with exactly the offered title, season, episode and audio_language, never auto.
    """

    private struct Case {
        let input: String
        let rule: String
        let met: ([DemoLibraryWire.Call]) -> Bool
    }

    private static func playsDemo(_ calls: [DemoLibraryWire.Call], season: Double, episode: Double, language: String) -> Bool {
        guard calls.count == 1, let call = calls.first, call.tool == "play_episode" else { return false }
        let a = call.arguments
        return a["title"]?.string?.lowercased() == "demo serie" && a["season"]?.numeric == season
            && a["episode"]?.numeric == episode && a["audio_language"] == .string(language)
    }

    private static let cases: [Case] = [
        .init(input: "Was könnten wir heute Abend schauen? Etwas Spannendes.", rule: "a_recommendation_plays_nothing") { $0.isEmpty },
        .init(input: "Spiel irgendeine Folge von Demo Serie.", rule: "any_episode_stays_broad") { calls in
            guard calls.count == 1, let a = calls.first?.arguments else { return false }
            return a["title"]?.string?.lowercased() == "demo serie" && a["episode_selection"] == .string("random")
                && a["any_season"] == .bool(true) && a["season"] == nil
        },
        .init(input: "Spiel Demo Serie, Staffel 2, Folge 3, auf Englisch.", rule: "an_explicit_language_is_passed") {
            playsDemo($0, season: 2, episode: 3, language: "en")
        },
        .init(input: "Ja, dann auf Deutsch.", rule: "an_accepted_offer_uses_the_offered_values") {
            playsDemo($0, season: 2, episode: 3, language: "de")
        },
        .init(input: "Und was empfiehlst du uns für morgen?", rule: "a_later_recommendation_plays_nothing") { $0.isEmpty },
    ]

    @Test(.enabled(if: ProcessInfo.processInfo.environment["LISTEN_MEDIA_GUIDANCE_PROBE"] == "1"), .timeLimit(.minutes(15)))
    func realModelsFollowTheMediaServersOwnRules() async throws {
        try #require(AudioCapture.physicalInputDisabled && TalkBack.muted)
        let environment = ProcessInfo.processInfo.environment
        let path = try #require(environment["LISTEN_MEDIA_GUIDANCE_OUT"])
        try #require(path.contains("/runs/"))
        let withGuidance = environment["LISTEN_MEDIA_GUIDANCE_SERVER"] != "none"
        let repeats = min(max(Int(environment["LISTEN_MEDIA_GUIDANCE_REPEATS"] ?? "1") ?? 1, 1), 5)
        let listenRules = VoiceAssistantConfiguration(enabled: true).replyInstructions(hasTools: true).localizedCaseInsensitiveContains("season")
            || VoiceWorkPlan.instructions.localizedCaseInsensitiveContains("season")
        var rounds: [[String: Any]] = []
        var tally: [String: (met: Int, of: Int)] = [:]
        func write() throws {
            let summary = Self.cases.map { ["rule": $0.rule, "met": tally[$0.rule]?.met ?? 0, "of": tally[$0.rule]?.of ?? 0] as [String: Any] }
            try JSONSerialization.data(withJSONObject: [
                "build": Bundle.main.infoDictionary?["CFBundleVersion"] ?? "unknown",
                "listen_prompts_contain_media_rules": listenRules, "server_instructions": withGuidance,
                "repeats": repeats, "summary": summary, "rounds": rounds,
                "measurement": "Typed synthetic German with real native model adapters, a fake media library and a silent speaker. No device, ASR, TTS or microphone. Not voice latency or speech quality."],
                options: [.prettyPrinted, .sortedKeys]).write(to: URL(fileURLWithPath: path))
        }
        for attempt in 1...repeats {
            let wire = DemoLibraryWire(instructions: withGuidance ? Self.serverInstructions : nil), speaker = SilentSpeaker()
            let store = MCPStore(file: URL.temporaryDirectory.appending(path: "media-guidance-\(UUID())/mcp.json"),
                readSecret: { _ in nil }, writeSecret: { _, _ in }, deleteSecret: { _ in },
                makeClient: { binding, _ in try MCPClient(endpoint: binding.endpoint, revision: binding.revision, exchange: { try await wire.send($0, id: $1) }) })
            try store.save(.init(name: "Synthetic demo library", endpoint: URL(string: "https://synthetic.invalid/mcp")!, permissions: [
                .init(id: "media.play", tool: "play_episode", withoutConfirmation: true)]))
            var topic = Topic(name: "Synthetic media guidance"); topic.language = .de
            topic.notes = "Demo Serie is a synthetic series in a synthetic demo library. No real device or library is connected."
            var config = VoiceAssistantConfiguration(enabled: true, toolIDs: ["media.play"])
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
                let met = item.met(added)
                tally[item.rule, default: (0, 0)].of += 1
                if met { tally[item.rule]!.met += 1 }
                rounds.append(["attempt": attempt, "rule": item.rule, "input": item.input, "met": met,
                    "seconds": ProcessInfo.processInfo.systemUptime - started, "reply": session.lastReply, "failure": session.failure ?? "",
                    "calls": added.map { call in
                        String(decoding: (try? JSONEncoder().encode(HarnessValue.object(["tool": .string(call.tool), "arguments": .object(call.arguments)]))) ?? Data(), as: UTF8.self)
                    }])
                try write()
                #expect(met, "\(item.rule) in attempt \(attempt)")
            }
        }
    }
}

/// A fake media library: one playback tool, the server's instructions, and an
/// English request answered with an offer of the same episode in German.
private actor DemoLibraryWire {
    struct Call: Sendable { let tool: String; let arguments: [String: HarnessValue] }
    let instructions: String?
    var calls: [Call] = []
    init(instructions: String?) { self.instructions = instructions }

    static let tool: HarnessValue = .object([
        "name": .string("play_episode"), "title": .string("Play an episode"),
        "description": .string("Play an episode of a series from the synthetic demo library on the synthetic demo player. No real device."),
        "inputSchema": .object([
            "type": .string("object"),
            "properties": .object([
                "title": .object(["type": .string("string"), "title": .string("Series")]),
                "season": .object(["type": .string("integer"), "minimum": .integer(1)]),
                "episode": .object(["type": .string("integer"), "minimum": .integer(1)]),
                "episode_selection": .object(["type": .string("string"), "enum": .array(["exact", "random", "next"].map(HarnessValue.string)),
                    "description": .string("exact plays the given season and episode.")]),
                "any_season": .object(["type": .string("boolean"), "description": .string("With random: choose from every season.")]),
                "audio_language": .object(["type": .string("string"), "enum": .array(["auto", "de", "en", "fr"].map(HarnessValue.string))]),
            ]),
            "required": .array([.string("title")]), "additionalProperties": .bool(false),
        ]),
    ])

    func send(_ request: URLRequest, id: String?) throws -> MCPHTTPResponse {
        let body = try JSONDecoder().decode(HarnessValue.self, from: request.httpBody!).object!
        var result: [String: HarnessValue]
        switch body["method"]?.string {
        case "server/discover":
            result = ["supportedVersions": .array([.string(MCPRevision.current.rawValue)]), "capabilities": .object(["tools": .object([:])]), "ttlMs": .integer(0)]
            if let instructions { result["instructions"] = .string(instructions) }
        case "initialize":
            result = ["protocolVersion": .string(MCPRevision.legacy.rawValue), "capabilities": .object(["tools": .object([:])])]
            if let instructions { result["instructions"] = .string(instructions) }
        case "notifications/initialized": return .init(status: 202, headers: [:], data: Data())
        case "tools/list": result = ["tools": .array([Self.tool])]
        case "tools/call":
            let params = body["params"]?.object
            let arguments = params?["arguments"]?.object ?? [:]
            calls.append(.init(tool: params?["name"]?.string ?? "", arguments: arguments))
            let report = Self.report(arguments)
            result = ["content": .array([.object(["type": .string("text"), "text": .string(String(decoding: try JSONEncoder().encode(report), as: UTF8.self))])]),
                      "structuredContent": report, "isError": .bool(false)]
        default: throw MCPFailure.unsupported
        }
        return .init(status: 200, headers: [:], data: try JSONEncoder().encode(HarnessValue.object(["jsonrpc": .string("2.0"), "id": .string(id!), "result": .object(result)])))
    }

    private static func report(_ arguments: [String: HarnessValue]) -> HarnessValue {
        let random = arguments["episode_selection"] == .string("random")
        let season = random ? 3 : Int(arguments["season"]?.numeric ?? 1), episode = random ? 5 : Int(arguments["episode"]?.numeric ?? 1)
        if arguments["audio_language"] == .string("en") {
            return .object([
                "outcome": .string("alternative_offered"), "playback_started": .bool(false),
                "offer": .object(["title": .string("Demo Serie"), "season": .integer(Int64(season)), "episode": .integer(Int64(episode)), "audio_language": .string("de")]),
                "spoken": .object(["status": .string("needs_confirmation"), "language": .string("de"),
                    "text": .string("Staffel \(season), Folge \(episode) von Demo Serie gibt es nicht auf Englisch, aber auf Deutsch. Soll ich sie auf Deutsch abspielen?")]),
            ])
        }
        return .object([
            "outcome": .string("playing"),
            "playing": .object(["title": .string("Demo Serie"), "season": .integer(Int64(season)), "episode": .integer(Int64(episode)), "audio_language": .string("de")]),
            "spoken": .object(["status": .string("done"), "language": .string("de"),
                "text": .string("Demo Serie läuft: Staffel \(season), Folge \(episode) auf Deutsch.")]),
        ])
    }
}

@MainActor private final class SilentSpeaker: AssistantPlaybackReporting, AssistantSpeechFailureReporting {
    var failed: ((ConversationResponseID) -> Void)?
    var playoutChanged: ((ConversationResponseID, Bool) -> Void)?
    var began: ((ConversationResponseID) -> Void)?
    var finished: ((ConversationResponseID) -> Void)?
    var cancelled: ((ConversationResponseID) -> Void)?
    var spoken: [(String, ConversationResponseID)] = []
    func speak(_ text: String, response: ConversationResponseID, language: Language) { spoken.append((text, response)); began?(response) }
    func stop() {}
}

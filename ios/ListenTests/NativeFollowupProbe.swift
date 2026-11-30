import Foundation
import Testing
@testable import Listen

/// Explicit owner opt-in. Synthetic text to the already configured reviewer only;
/// no recordings, model-answer generation, tool gateway, microphone or playback.
@MainActor @Suite struct NativeFollowupProbe {
    @Test(.enabled(if: ProcessInfo.processInfo.environment["LISTEN_FOLLOWUP_PROBE"] == "1"), .timeLimit(.minutes(2)))
    func reviewUrgencyAndChangedConstraintsWithoutActions() async throws {
        try #require(AudioCapture.physicalInputDisabled && TalkBack.muted)
        var topic = Topic(name: "Synthetic follow-up review"); topic.language = .de
        var system = try #require(ListenSystem.builtIns.first { $0.id == "voice-assistant" })
        var configuration = system.configuration ?? SystemConfig()
        var voice = configuration.conversation ?? VoiceAssistantConfiguration(enabled: true)
        voice.adaptiveRouting = true
        configuration.conversation = voice; system.configuration = configuration
        let reviewer = try #require(SessionModel.plan(for: topic, listenSystem: system).settings.decisionClient)
        let cases: [(String, [String], VoiceFollowup.Relation)] = [
            ("Bitte beeil dich.", [], .keep),
            ("Gib Gas, gib Gummi.", [], .keep),
            ("Gummi.", ["Gib Gas, gib Gummi."], .keep),
            ("Wo bleibt das?", [], .keep),
            ("Nimm stattdessen die andere Option.", [], .supersede),
            ("Nein, führe das nicht aus.", [], .supersede),
            ("Was ist zwei plus zwei?", [], .newOrUnclear),
        ]
        var results: [[String: Any]] = []
        for (text, progress, expected) in cases {
            let payload: HarnessValue = .object([
                "active_requests": .array([.string("Eine der vorgeschlagenen Serien auswählen und ihre erste Folge vorbereiten.")]),
                "earlier_progress_followups": .array(progress.map(HarnessValue.string)),
                "followups_in_order": .array([.string(text)]),
                "awaiting_confirmation": .bool(false), "dispatched_work": .bool(false)])
            let began = ProcessInfo.processInfo.systemUptime
            var raw = ""
            for try await chunk in AssistantDeadlineClient(base: reviewer, timeout: .milliseconds(1200))
                .stream(model: "typesafe/\(JevClient.model)", system: VoiceFollowup.instructions,
                        user: try VoiceTurnInput.encode(payload), maxTokens: 0) {
                if case .text(let part) = chunk { raw += part }
            }
            let observed = VoiceFollowup.read(raw)
            results.append(["text": text, "expected": expected.rawValue, "observed": observed.rawValue,
                            "raw": raw, "seconds": ProcessInfo.processInfo.systemUptime - began])
        }
        let report: [String: Any] = ["scope": "Synthetic reviewer classification only, no actions or voice latency claim", "results": results]
        let path = ProcessInfo.processInfo.environment["LISTEN_FOLLOWUP_PROBE_OUTPUT"]
            .map { URL(fileURLWithPath: $0) } ?? URL.cachesDirectory.appending(path: "listen-followup-probe.private.json")
        try JSONSerialization.data(withJSONObject: report, options: [.sortedKeys, .prettyPrinted]).write(to: path)
        for row in results { #expect(row["expected"] as? String == row["observed"] as? String, "Synthetic follow-up: \(row["text"] ?? "")") }
    }
}

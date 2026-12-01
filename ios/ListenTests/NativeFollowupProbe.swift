import Foundation
import Testing
@testable import Listen

/// Explicit owner opt-in. Synthetic text to the already configured reviewer only;
/// no recordings, model-answer generation, tool gateway, microphone or playback.
@MainActor @Suite struct NativeFollowupProbe {
    @Test(.enabled(if: ProcessInfo.processInfo.environment["LISTEN_FOLLOWUP_PROBE"] == "1"), .timeLimit(.minutes(2)))
    func reviewUrgencyAndChangedConstraintsWithoutActions() async throws {
        try #require(AudioCapture.physicalInputDisabled && TalkBack.muted)
        // The isolated diagnostic bundle has its own preferences. Use the configured
        // credential through the native adapter without changing the owner's settings.
        let key = try #require(Keychain.get(Connector.jev.rawValue))
        let reviewer = JevClient(key: key)
        let cases: [(String, [String], VoiceFollowup.Relation)] = [
            ("Bitte beeil dich.", [], .keep),
            ("Gib Gas, gib Gummi.", [], .keep),
            ("Gummi.", ["Gib Gas, gib Gummi."], .keep),
            ("Zack.", ["Jetzt aber zack, zack."], .keep),
            ("Chop.", ["Chop chop, please."], .keep),
            ("Hurra!", [], .keep), // Encouragement is keep, not incidental.
            ("Da zwitschert gerade ein Vogel.", [], .incidental),
            ("Die zweite Option.", [], .supersede),
            ("Nicht diese.", [], .supersede),
            ("Ich meine die Serie Gummibärenbande.", ["Gib Gas, gib Gummi."], .supersede),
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
        for row in results {
            // A low-confidence correction must also replace the old request through
            // the conservative ordinary path. It must never preserve the old work.
            let expected = row["expected"] as? String, observed = row["observed"] as? String
            #expect(expected == observed || (expected == "supersede" && observed == "new_or_unclear"),
                    "Synthetic follow-up: \(row["text"] ?? "")")
        }
    }
}

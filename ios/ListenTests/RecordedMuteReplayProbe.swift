import Foundation
import CryptoKit
import Speech
import Testing
@testable import Listen

/// Explicit, local-only recognition replay. Transcript strings are output data;
/// A real session hands text to a local fixed-response double with no bound tools.
/// No network inference, physical input, device gateway or audible speech is used.
@MainActor @Suite struct RecordedMuteReplayProbe {
    private struct Span { let start: Int; let end: Int }

    private func spans(in events: Data, sampleCount: Int) throws -> [Span] {
        var through: Double?, generatedSamples = 0, result: [Span] = []
        for line in events.split(separator: 10) {
            let row = try #require(try JSONSerialization.jsonObject(with: Data(line)) as? [String: Any])
            if row["kind"] as? String == "voice_recognition", row["state"] as? String == "input_muted" {
                through = (row["discard_before_s"] as? NSNumber)?.doubleValue
            }
            if row["kind"] as? String == "microphone", row["muted"] as? Bool == false {
                let duration = try #require((row["generated_silence_seconds"] as? NSNumber)?.doubleValue)
                let active = try #require(through)
                try #require(duration.isFinite && (0...600).contains(duration)
                    && active.isFinite && (0...600).contains(active))
                let count = Int(duration * WireProtocol.sampleRate)
                let start = Int((active * WireProtocol.sampleRate).rounded()) + generatedSamples
                let end = start + count
                try #require(start >= (result.last?.end ?? 0) && end <= sampleCount && end > start)
                result.append(Span(start: start, end: end))
                generatedSamples += count
                through = nil
            }
        }
        // A recording with no mute events is also useful as an independent holdout.
        // An unmatched mute boundary is incomplete metadata and remains an error.
        try #require(through == nil && result.count <= 64)
        return result
    }

    @Test func recordedMuteBoundariesUseTheAudioClockAndExactGeneratedSamples() throws {
        let metadata = Data(#"""
{"kind":"voice_recognition","state":"input_muted","discard_before_s":1}
{"kind":"microphone","muted":false,"generated_silence_seconds":2}
{"kind":"voice_recognition","state":"input_muted","discard_before_s":2}
{"kind":"microphone","muted":false,"generated_silence_seconds":1}
"""#.utf8)
        let plan = try spans(in: metadata, sampleCount: 96_000)
        #expect(plan.count == 2 && plan[0].start == 16_000 && plan[0].end == 48_000)
        #expect(plan[1].start == 64_000 && plan[1].end == 80_000)
        #expect(try spans(in: Data("{\"kind\":\"session\"}".utf8), sampleCount: 96_000).isEmpty)
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["LISTEN_ASR_RECORDED_MUTE_PROBE"] == "1"), .timeLimit(.minutes(5)))
    func replayOnlyCapturedAudioAcrossTheOriginalMuteBoundaries() async throws {
        try #require(AudioCapture.physicalInputDisabled && TalkBack.muted)
        let env = ProcessInfo.processInfo.environment
        let audioPath = try #require(env["LISTEN_ASR_RECORDED_MUTE_AUDIO"])
        let eventPath = try #require(env["LISTEN_ASR_RECORDED_MUTE_EVENTS"])
        let outputPath = try #require(env["LISTEN_ASR_RECORDED_MUTE_OUT"])
        try #require([audioPath, eventPath, outputPath].allSatisfy { $0.hasPrefix("/") && $0.contains("/runs/") })
        let files = FileManager.default
        let size = try #require(try files.attributesOfItem(atPath: audioPath)[.size] as? NSNumber).intValue
        let eventSize = try #require(try files.attributesOfItem(atPath: eventPath)[.size] as? NSNumber).intValue
        try #require((44...20_000_000).contains(size) && (1...8_000_000).contains(eventSize))
        let wav = try Data(contentsOf: URL(fileURLWithPath: audioPath))
        func integer(_ start: Int, _ count: Int) -> Int {
            wav[start..<(start + count)].enumerated().reduce(0) { $0 | Int($1.element) << ($1.offset * 8) }
        }
        try #require(String(decoding: wav.prefix(4), as: UTF8.self) == "RIFF" && integer(20, 2) == 1
            && integer(22, 2) == 1 && integer(24, 4) == 16_000 && integer(34, 2) == 16
            && integer(40, 4) == wav.count - 44)
        let pcm = Data(wav.dropFirst(44))
        let plan = try spans(in: Data(contentsOf: URL(fileURLWithPath: eventPath)), sampleCount: pcm.count / 2)
        // A clock mismatch is an error, not permission to remove real speech.
        for span in plan { try #require(pcm[(span.start * 2)..<(span.end * 2)].allSatisfy { $0 == 0 }) }
        var locale: Locale?
        for name in ["de-CH", "de-DE"] {
            if let match = await SpeechTranscriber.supportedLocale(equivalentTo: Locale(identifier: name)) { locale = match; break }
        }
        let module = SpeechTranscriber(locale: try #require(locale), preset: .timeIndexedProgressiveTranscription)
        try #require(try await AssetInventory.assetInstallationRequest(supporting: [module]) == nil,
                     "This explicit replay only uses already installed local speech assets.")
        let transport = LocalTransport(language: .de, framing: .utterance)
        var config = VoiceAssistantConfiguration(enabled: true)
        config.speakReplies = false; config.keepNotes = false
        let sink = RecordedReplayModel()
        let store = MCPStore(file: URL.temporaryDirectory.appending(path: "recorded-handoff-\(UUID())/mcp.json"),
            readSecret: { _ in nil }, writeSecret: { _, _ in }, deleteSecret: { _ in })
        let session = VoiceAssistantSession(topic: Topic(name: "Synthetic local recording replay"),
            system: try #require(ListenSystem.builtIns.first { $0.id == "voice-assistant" }),
            configuration: config, client: sink, model: "synthetic/local", speaker: RecordedReplaySilentVoice(), toolStore: store)
        session.start()
        for _ in 0..<100 where !session.ready { try await Task.sleep(for: .milliseconds(5)) }
        try #require(session.ready)
        session.heardQuiet(for: 0)
        defer { session.stop() }
        var pendingDrafts: [UInt64: TranscriptSegment] = [:]
        var ready = false, failed = false, phase = 0, events: [[String: Any]] = [], rows: [[String: Any]] = []
        let began = ProcessInfo.processInfo.systemUptime
        transport.onEvent = { event in
            guard case .envelope(let envelope) = event else { return }
            switch envelope.event {
            case .state(.listening, _): ready = true
            case .error: failed = true
            case .transcript(let segment):
                if segment.isFinal { pendingDrafts[segment.segmentID] = nil } else { pendingDrafts[segment.segmentID] = segment }
                session.receive(segment)
                events.append(["phase": phase, "segment_id": String(segment.segmentID), "revision": segment.revision,
                    "final": segment.isFinal, "text": segment.text, "start_ms": segment.startMs, "end_ms": segment.endMs,
                    "probe_t": ProcessInfo.processInfo.systemUptime - began])
            default: break
            }
        }
        func save() throws {
            let artifact: [String: Any] = ["scope": "Local recorded-audio ASR and real-session handoff to a fixed-response local double. Original generated mute silence was verified and skipped. No network model, bound tool, microphone or audible speaker. Accelerated replay timings are not live response latency.",
                "audio_sha256": SHA256.hash(data: wav).map { String(format: "%02x", $0) }.joined(),
                "skipped_muted_samples": plan.reduce(0) { $0 + $1.end - $1.start }, "mute_boundaries": plan.count,
                "seals": rows, "transcripts": events]
            try JSONSerialization.data(withJSONObject: artifact, options: [.prettyPrinted, .sortedKeys])
                .write(to: URL(fileURLWithPath: outputPath), options: .atomic)
            try files.setAttributes([.posixPermissions: 0o600], ofItemAtPath: outputPath)
        }
        transport.connect(); transport.send(.start(language: .de, contextVersion: 0))
        defer { transport.disconnect() }
        let deadline = ContinuousClock.now + .seconds(20)
        while !ready, !failed, ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(20)) }
        try #require(ready && !failed)
        var cursor = 0, sequence: UInt32 = 0
        for index in 0...plan.count {
            phase = index
            let end = index < plan.count ? plan[index].start : pcm.count / 2
            let sourceStart = cursor
            for offset in stride(from: cursor * 2, to: end * 2, by: WireProtocol.frameBytes) {
                sequence += 1
                let frame = pcm.subdata(in: offset..<min(offset + WireProtocol.frameBytes, end * 2))
                transport.sendAudio(.init(seq: sequence, captureMs: UInt64(sequence) * 100, pcm: frame))
                try await Task.sleep(for: .milliseconds(20))
            }
            let before = events.count
            let receivedBefore = await sink.inputs.count
            let drafts = pendingDrafts.values.sorted { $0.segmentID < $1.segmentID }
            let boundary = session.setMicrophoneMuted(true)
            let seal = await transport.sealInputBeforeMute()
            let valid = seal.completing(drafts, borrowedPrefix: false) != nil
            let handedOff = boundary.map { session.completeMicrophoneMute(seal, boundary: $0) } ?? false
            let committedText = session.lastUser
            for _ in 0..<100 where session.thinking { try await Task.sleep(for: .milliseconds(5)) }
            let received = await sink.inputs
            if handedOff { #expect(received.count > receivedBefore, "A sealed turn must reach the actual local model stream") }
            let payload = received.last.flatMap { try? JSONDecoder().decode(HarnessValue.self, from: Data($0.utf8)) }
            let latestText: String?
            if case .array(let messages) = payload?.object?["messages"] {
                latestText = messages.last(where: { $0.object?["role"]?.string == "user" })?.object?["text"]?.string
            } else { latestText = nil }
            if handedOff {
                let finalTail = try #require(seal.completing(drafts, borrowedPrefix: false)).map(\.text).joined(separator: " ")
                // The turn may also contain preceding, already-finalized sentences.
                #expect(latestText == committedText && latestText?.hasSuffix(finalTail) == true,
                        "The sink must receive the full committed turn and its provider-final constraint tail")
            }
            #expect(events.count == before, "No ordinary transcripts may escape while input is muted")
            rows.append(["phase": phase, "source_start_ms": Double(sourceStart) / 16,
                "source_end_ms": Double(end) / 16, "outcome": seal.outcome.rawValue,
                "elapsed_ms": seal.elapsedMs, "analyzer_through_ms": seal.analyzerThroughMs,
                "captured_through_ms": seal.throughMs, "pending_drafts": drafts.count,
                "complete_provider_validation": valid, "handed_off": handedOff,
                "local_sink_received": received.count - receivedBefore, "local_sink_latest_text": latestText ?? "",
                "provider_finals": seal.segments.map { ["segment_id": String($0.segmentID), "revision": $0.revision,
                    "text": $0.text, "start_ms": $0.startMs, "end_ms": $0.endMs] as [String: Any] }])
            try save()
            try #require(!failed)
            // The owner may unmute even after a timeout; recovery is never gated.
            transport.setInputMuted(false)
            session.setMicrophoneMuted(false)
            pendingDrafts.removeAll()
            cursor = index < plan.count ? plan[index].end : end
        }
        #expect(!events.isEmpty && rows.count == plan.count + 1)
        let totalReceived = await sink.inputs.count
        #expect(rows.contains { $0["handed_off"] as? Bool == true && ($0["local_sink_received"] as? Int ?? 0) > 0 }
            || (plan.isEmpty && totalReceived > 0))
    }
}

private actor RecordedReplayModel: ModelClient {
    var inputs: [String] = []
    nonisolated func stream(model: String, system: String, user: String, maxTokens: Int) -> AsyncThrowingStream<ModelChunk, Error> {
        AsyncThrowingStream { c in Task { await self.receive(user); c.yield(.text("Recorded request received by the local test sink.")); c.finish() } }
    }
    private func receive(_ input: String) { inputs.append(input) }
}

@MainActor private final class RecordedReplaySilentVoice: AssistantSpeechOutput {
    var began: ((ConversationResponseID) -> Void)?
    var finished: ((ConversationResponseID) -> Void)?
    var cancelled: ((ConversationResponseID) -> Void)?
    func speak(_ text: String, response: ConversationResponseID, language: Language) {}
    func stop() {}
}

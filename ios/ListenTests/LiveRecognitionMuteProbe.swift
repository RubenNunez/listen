import Foundation
import Speech
import Testing
@testable import Listen

/// Explicitly file-fed real SpeechAnalyzer regression. No microphone, model,
/// assistant, tool executor or audio player is constructed. Recognized text is data.
@MainActor @Suite struct LiveRecognitionMuteProbe {
    @Test(.enabled(if: ProcessInfo.processInfo.environment["LISTEN_ASR_MUTE_SEAL_PROBE"] == "1"), .timeLimit(.minutes(2)))
    func capturedAudioFinalizesWithoutAcceptingMutedFramesAndResumesAcrossSeals() async throws {
        try #require(AudioCapture.physicalInputDisabled && TalkBack.muted)
        let env = ProcessInfo.processInfo.environment
        let path = try #require(env["LISTEN_ASR_MUTE_AUDIO"]), output = try #require(env["LISTEN_ASR_MUTE_OUT"])
        try #require(path.contains("/runs/") && output.contains("/runs/"))
        let wav = try Data(contentsOf: URL(fileURLWithPath: path))
        func integer(_ start: Int, _ count: Int) -> Int {
            wav[start..<(start + count)].enumerated().reduce(0) { $0 | Int($1.element) << ($1.offset * 8) }
        }
        try #require(wav.count >= 44 + WireProtocol.frameBytes * 60 && wav.count <= 1_000_000)
        try #require(String(decoding: wav.prefix(4), as: UTF8.self) == "RIFF" && integer(20, 2) == 1
            && integer(22, 2) == 1 && integer(24, 4) == 16_000 && integer(34, 2) == 16
            && integer(40, 4) == wav.count - 44)
        var locale: Locale?
        for name in ["de-CH", "de-DE"] {
            if let supported = await SpeechTranscriber.supportedLocale(equivalentTo: Locale(identifier: name)) { locale = supported; break }
        }
        let module = SpeechTranscriber(locale: try #require(locale), preset: .timeIndexedProgressiveTranscription)
        try #require(try await AssetInventory.assetInstallationRequest(supporting: [module]) == nil,
                     "Only already installed local recognition assets may be used.")
        let pcm = Data(wav.dropFirst(44)), transport = LocalTransport(language: .de, framing: .utterance)
        var ready = false, failed = false, events: [TranscriptSegment] = []
        transport.onEvent = { event in
            guard case .envelope(let envelope) = event else { return }
            switch envelope.event {
            case .state(.listening, _): ready = true
            case .error: failed = true
            case .transcript(let segment): events.append(segment)
            default: break
            }
        }
        func wait(_ test: () -> Bool) async throws {
            let deadline = ContinuousClock.now + .seconds(20)
            while !test(), !failed, ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(20)) }
            try #require(test() && !failed)
        }
        transport.connect(); transport.send(.start(language: .de, contextVersion: 0))
        defer { transport.disconnect() }
        try await wait { ready }
        var sequence: UInt32 = 0, rows: [[String: Any]] = []
        for phase in 0..<3 {
            let previous = events.map(\.segmentID).max() ?? 0
            for offset in stride(from: 0, to: pcm.count, by: WireProtocol.frameBytes) {
                sequence += 1
                var frame = pcm.subdata(in: offset..<min(offset + WireProtocol.frameBytes, pcm.count))
                if frame.count < WireProtocol.frameBytes { frame.append(Data(count: WireProtocol.frameBytes - frame.count)) }
                transport.sendAudio(.init(seq: sequence, captureMs: UInt64(sequence) * 100, pcm: frame))
                try await Task.sleep(for: .milliseconds(20))
            }
            try await wait { events.contains { $0.segmentID > previous && !$0.isFinal } }
            let captured = sequence, before = events.count
            let seal = Task { await transport.sealInputBeforeMute() }
            try await Task.sleep(for: .milliseconds(20))
            for _ in 0..<10 {
                transport.sendAudio(.init(seq: sequence + 1, captureMs: UInt64(sequence + 1) * 100,
                    pcm: Data(count: WireProtocol.frameBytes)))
            }
            let result = await seal.value
            #expect(events.count == before, "sealed finals do not enter the ordinary muted transcript stream")
            try #require(result.outcome == .finalized && !result.segments.isEmpty)
            #expect(result.segments.allSatisfy { $0.isFinal && $0.segmentID > previous })
            // No generated mute silence was accepted into the recognizer clock.
            #expect(result.analyzerThroughMs <= UInt64(captured) * 100 + 10)
            #expect(result.analyzerThroughMs + 10 >= UInt64(captured) * 100)
            rows.append(["phase": phase, "provisional_events_before_mute": before,
                "final_segments": result.segments.count, "captured_through_ms": result.throughMs,
                "outcome": result.outcome.rawValue, "ordinary_muted_events": events.count - before])
            transport.setInputMuted(false)
            let resumed = events.count
            try await Task.sleep(for: .milliseconds(100))
            #expect(events.count == resumed, "late sealed results must not become a resumed request")
            for _ in 0..<5 { transport.setInputMuted(true); transport.setInputMuted(false) }
        }
        try JSONSerialization.data(withJSONObject: ["scope": "Synthetic file-fed local recognition only; no assistant, model, action, microphone or speaker. Accelerated feed is not a live response benchmark.", "phases": rows], options: [.prettyPrinted, .sortedKeys])
            .write(to: URL(fileURLWithPath: output), options: .atomic)
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["LISTEN_ASR_MUTE_PROBE"] == "1"), .timeLimit(.minutes(2)))
    func realRecognitionContinuesAfterMuteAndRapidToggles() async throws {
        try #require(AudioCapture.physicalInputDisabled)
        let path = try #require(ProcessInfo.processInfo.environment["LISTEN_ASR_MUTE_AUDIO"])
        let output = try #require(ProcessInfo.processInfo.environment["LISTEN_ASR_MUTE_OUT"])
        try #require(path.contains("/runs/") && output.contains("/runs/"))
        let wav = try Data(contentsOf: URL(fileURLWithPath: path))
        try #require(wav.count >= 44 + WireProtocol.frameBytes * 60 && String(decoding: wav.prefix(4), as: UTF8.self) == "RIFF")
        let pcm = wav.subdata(in: 44..<(44 + WireProtocol.frameBytes * 60))
        let transport = LocalTransport(language: .de, framing: .utterance)
        var ready = false, failure = false, phase = 0
        var segments: [(phase: Int, id: UInt64, start: UInt64, end: UInt64)] = []
        transport.onEvent = { event in
            guard case .envelope(let envelope) = event else { return }
            switch envelope.event {
            case .state(.listening, _): ready = true
            case .transcript(let segment) where segment.text.contains(where: \.isLetter):
                segments.append((phase, segment.segmentID, segment.startMs, segment.endMs))
            case .error: failure = true
            default: break
            }
        }
        transport.connect(); transport.send(.start(language: .de, contextVersion: 0))
        defer { transport.disconnect() }
        func wait(_ condition: () -> Bool) async throws {
            for _ in 0..<1000 {
                if condition() { return }
                try await Task.sleep(for: .milliseconds(20))
            }
            Issue.record("Timed out waiting for file-fed SpeechAnalyzer progress")
        }
        var sequence: UInt32 = 0
        func feed() async throws {
            for index in 0..<60 {
                sequence += 1
                transport.sendAudio(.init(seq: sequence, captureMs: UInt64(sequence) * 100,
                    pcm: pcm.subdata(in: (index * WireProtocol.frameBytes)..<((index + 1) * WireProtocol.frameBytes))))
                try await Task.sleep(for: .milliseconds(20))
            }
            transport.endUtterance()
        }
        try await wait { ready || failure }
        try #require(ready && !failure)
        try await feed(); try await wait { segments.contains { $0.phase == 0 } }
        let before = segments.map(\.id).max() ?? 0
        let mutedCount = segments.count
        transport.setInputMuted(true)
        try await Task.sleep(for: .milliseconds(200))
        #expect(segments.count == mutedCount)
        transport.setInputMuted(false)
        try await Task.sleep(for: .milliseconds(200))
        #expect(segments.count == mutedCount, "late old recognition must not become a new post-mute turn")
        phase = 1
        try await feed(); try await wait { segments.contains { $0.phase == 1 && $0.id > before } }
        let after = segments.map(\.id).max() ?? 0
        for _ in 0..<5 {
            transport.setInputMuted(true)
            try await Task.sleep(for: .milliseconds(20))
            transport.setInputMuted(false)
        }
        phase = 2
        try await feed(); try await wait { segments.contains { $0.phase == 2 && $0.id > after } }
        let counts = (0...2).map { index in segments.filter { $0.phase == index }.count }
        #expect(!failure && counts.allSatisfy { $0 > 0 })
        let receipt: [String: Any] = ["measurement": "File-fed real on-device SpeechAnalyzer, accelerated input repeated across one mute and five rapid toggles. No mic, playback, model or tool calls; no acoustic latency claim.", "recognized_events_per_phase": counts, "last_segment_id": segments.map(\.id).max() ?? 0]
        try JSONSerialization.data(withJSONObject: receipt, options: [.prettyPrinted, .sortedKeys]).write(to: URL(fileURLWithPath: output))
    }
}

import Foundation
import CryptoKit
import Speech
import Testing
@testable import Listen

/// Explicit local, file-fed comparison of the actual transport's committed text.
/// No microphone, player, answer model, tools or owner topic is constructed.
@MainActor @Suite struct NativeRecognitionQualityProbe {
    private struct Manifest: Decodable {
        var cases: [Clip]
        struct Clip: Decodable { var id: String; var file: String; var seconds: Double; var sha256: String }
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["LISTEN_ASR_QUALITY_PROBE"] == "1"), .timeLimit(.minutes(5)))
    func compareFixedSyntheticAudioThroughTheActualSentenceTransport() async throws {
        let env = ProcessInfo.processInfo.environment
        try #require(AudioCapture.physicalInputDisabled && TalkBack.muted)
        let input = try #require(env["LISTEN_ASR_QUALITY_MANIFEST"])
        let output = try #require(env["LISTEN_ASR_QUALITY_OUTPUT"])
        try #require(input.contains("/runs/") && output.contains("/runs/"))
        let manifest = try JSONDecoder().decode(Manifest.self, from: Data(contentsOf: URL(fileURLWithPath: input)))
        try #require((1...16).contains(manifest.cases.count))
        var locale: Locale?
        for name in ["de-CH", "de-DE"] {
            if let supported = await SpeechTranscriber.supportedLocale(equivalentTo: Locale(identifier: name)) { locale = supported; break }
        }
        let module = SpeechTranscriber(locale: try #require(locale), preset: .timeIndexedProgressiveTranscription)
        try #require(try await AssetInventory.assetInstallationRequest(supporting: [module]) == nil,
                     "Use installed local speech assets only; this probe never downloads a model.")
        var rows: [[String: Any]] = []
        func save() throws {
            try JSONSerialization.data(withJSONObject: rows, options: [.prettyPrinted, .sortedKeys])
                .write(to: URL(fileURLWithPath: output), options: .atomic)
        }
        for (index, clip) in manifest.cases.enumerated() {
            try #require(clip.file.contains("/runs/") && clip.id.count <= 80 && clip.seconds > 0 && clip.seconds <= 30)
            let bytes = try Data(contentsOf: URL(fileURLWithPath: clip.file))
            let digest = SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
            try #require(digest == clip.sha256 && bytes.count >= 44 && bytes.count < 1_000_000)
            func integer(_ start: Int, _ count: Int) -> Int {
                bytes[start..<(start + count)].enumerated().reduce(0) { $0 | Int($1.element) << ($1.offset * 8) }
            }
            try #require(String(decoding: bytes.prefix(4), as: UTF8.self) == "RIFF"
                && integer(20, 2) == 1 && integer(22, 2) == 1 && integer(24, 4) == 16_000
                && integer(34, 2) == 16 && integer(40, 4) == bytes.count - 44)
            let pcm = Data(bytes.dropFirst(44))
            let modes = index.isMultiple(of: 2) ? ["fast", "normal"] : ["normal", "fast"]
            for mode in modes {
                let transport = mode == "fast"
                    ? LocalTransport(language: .de, framing: .utterance, reportingOptions: [.volatileResults, .fastResults])
                    : LocalTransport(language: .de, framing: .utterance, reportingOptions: [.volatileResults])
                var ready = false, failed = false
                var latest: [UInt64: TranscriptSegment] = [:]
                var events: [[String: Any]] = []
                let began = ProcessInfo.processInfo.systemUptime
                var lastEvent = began
                transport.onEvent = { event in
                    guard case .envelope(let envelope) = event else { return }
                    switch envelope.event {
                    case .state(.listening, _): ready = true
                    case .error: failed = true
                    case .transcript(let segment):
                        latest[segment.segmentID] = segment
                        lastEvent = ProcessInfo.processInfo.systemUptime
                        events.append(["id": segment.segmentID, "revision": segment.revision,
                            "final": segment.isFinal, "text": segment.text, "t": lastEvent - began,
                            "start_ms": segment.startMs, "end_ms": segment.endMs])
                    default: break
                    }
                }
                transport.connect(); transport.send(.start(language: .de, contextVersion: 0))
                do {
                    let startup = ContinuousClock.now + .seconds(20)
                    while !ready && !failed && ContinuousClock.now < startup { try await Task.sleep(for: .milliseconds(20)) }
                    try #require(ready && !failed)
                    var serial: UInt32 = 0
                    // Same accelerated feed for both modes; these timings do not measure live response latency.
                    for offset in stride(from: 0, to: pcm.count, by: WireProtocol.frameBytes) {
                        serial += 1
                        var frame = pcm.subdata(in: offset..<min(offset + WireProtocol.frameBytes, pcm.count))
                        if frame.count < WireProtocol.frameBytes { frame.append(Data(count: WireProtocol.frameBytes - frame.count)) }
                        transport.sendAudio(.init(seq: serial, captureMs: UInt64(serial) * 100, pcm: frame))
                        try await Task.sleep(for: .milliseconds(20))
                    }
                    for _ in 0..<20 {
                        serial += 1
                        transport.sendAudio(.init(seq: serial, captureMs: UInt64(serial) * 100, pcm: Data(count: WireProtocol.frameBytes)))
                        try await Task.sleep(for: .milliseconds(20))
                    }
                    transport.endUtterance()
                    let deadline = ContinuousClock.now + .seconds(10)
                    while ContinuousClock.now < deadline {
                        if failed || !latest.isEmpty && latest.values.allSatisfy(\.isFinal)
                            && ProcessInfo.processInfo.systemUptime - lastEvent > 0.5 { break }
                        try await Task.sleep(for: .milliseconds(20))
                    }
                    try #require(!failed && !latest.isEmpty && latest.values.allSatisfy(\.isFinal))
                    rows.append(["id": clip.id, "condition": mode,
                        "committed_text": latest.keys.sorted().compactMap { latest[$0]?.text }.joined(separator: " "),
                        "events": events, "reference": "Synthetic script only; not independently annotated acoustic ground truth",
                        "timing_scope": "accelerated file-fed transport; not live or acoustic latency"])
                    try save()
                    transport.disconnect()
                } catch {
                    transport.disconnect()
                    rows.append(["id": clip.id, "condition": mode, "error": String(describing: error), "events": events])
                    try save()
                    throw error
                }
            }
        }
    }
}

import Foundation
import Testing
@testable import Listen

@MainActor @Suite struct VoiceRecognitionFraming {
    @MainActor private final class Tape {
        var events: [TranscriptSegment] = []
        var latest: [UInt64: TranscriptSegment] {
            events.reduce(into: [:]) { $0[$1.segmentID] = $1 }
        }
        func attach(_ transport: LocalTransport) {
            transport.onEvent = { [weak self] event in
                if case .envelope(let envelope) = event, case .transcript(let segment) = envelope.event {
                    self?.events.append(segment)
                }
            }
        }
    }

    @Test func provisionalPunctuationCannotFreezeANegationOutOfTheUtterance() throws {
        let transport = LocalTransport(language: .de, framing: .utterance), tape = Tape()
        tape.attach(transport)
        transport.heard("Schalte das Licht rot. Danach warte.", isFinal: false, audioEnd: 0)
        let first = try #require(tape.events.first)
        #expect(!tape.events.contains { $0.isFinal })
        transport.heard("Schalte das Licht nicht rot. Danach warte.", isFinal: false, audioEnd: 0)
        let revised = try #require(tape.events.last)
        #expect(revised.segmentID == first.segmentID && revised.revision > first.revision)
        #expect(revised.text == "Schalte das Licht nicht rot. Danach warte." && !revised.isFinal)
        transport.heard(revised.text, isFinal: true, audioEnd: 0)
        #expect(tape.latest.count == 1)
        #expect(tape.latest[first.segmentID]?.text == revised.text && tape.latest[first.segmentID]?.isFinal == true)
    }

    @Test func sentenceMergesStayRevisionsAndRealFinalsAdvanceIdentity() throws {
        let transport = LocalTransport(language: .de, framing: .utterance), tape = Tape()
        tape.attach(transport)
        transport.heard("Bring die Akte. Nicht die Mappe.", isFinal: false, audioEnd: 0)
        let id = try #require(tape.events.first?.segmentID)
        transport.heard("Bring die Akte nicht die Mappe.", isFinal: true, audioEnd: 0)
        #expect(tape.latest[id]?.text == "Bring die Akte nicht die Mappe.")
        #expect(tape.latest.count == 1 && tape.latest[id]?.isFinal == true)
        transport.heard("Pause.", isFinal: false, audioEnd: 0)
        let next = try #require(tape.events.last)
        #expect(next.segmentID > id && !next.isFinal)
        #expect(tape.latest[id]?.text == "Bring die Akte nicht die Mappe.")
        transport.heard("Pause.", isFinal: true, audioEnd: 0)
        #expect(tape.latest[next.segmentID]?.isFinal == true)
    }

    @Test func legacySentenceModeStillStreamsCompletedSentences() {
        let transport = LocalTransport(language: .de), tape = Tape()
        tape.attach(transport)
        transport.heard("Ein Satz. Noch einer.", isFinal: false, audioEnd: 0)
        #expect(tape.events.count == 2)
        #expect(tape.events.first?.isFinal == true && tape.events.last?.isFinal == false)
    }

    private struct Model: ModelClient {
        func stream(model: String, system: String, user: String, maxTokens: Int) -> AsyncThrowingStream<ModelChunk, Error> {
            .init { $0.yield(.text("Verstanden.")); $0.finish() }
        }
    }
    private final class Silent: AssistantSpeechOutput {
        var began: ((ConversationResponseID) -> Void)?
        var finished: ((ConversationResponseID) -> Void)?
        var cancelled: ((ConversationResponseID) -> Void)?
        func speak(_ text: String, response: ConversationResponseID, language: Language) { Issue.record("Unexpected audio") }
        func stop() {}
    }

    @Test func theVoiceModelReceivesTheRevisedWholeTurnExactlyOnce() async throws {
        let root = URL.temporaryDirectory.appending(path: "asr-framing-\(UUID())")
        defer { try? FileManager.default.removeItem(at: root) }
        let store = MCPStore(file: root.appending(path: "mcp.json"), readSecret: { _ in nil }, writeSecret: { _, _ in }, deleteSecret: { _ in })
        var configuration = VoiceAssistantConfiguration(enabled: true)
        configuration.keepNotes = false; configuration.speakReplies = false
        let silent = Silent()
        let session = VoiceAssistantSession(topic: Topic(name: "Synthetic revision"),
            system: try #require(ListenSystem.builtIns.first { $0.id == "voice-assistant" }),
            configuration: configuration, client: Model(), model: "synthetic", speaker: silent,
            toolStore: store, makeSpeaker: { _ in silent }, releaseOtherVoices: { _ in })
        defer { session.stop() }
        var turns: [String] = []
        session.record = { kind, fields in if kind == "voice_user", let text = fields["text"] as? String { turns.append(text) } }
        session.start(store: store)
        for _ in 0..<200 { if session.ready { break }; try await Task.sleep(for: .milliseconds(5)) }
        try #require(session.ready)
        session.heardQuiet(for: 0)
        session.onTurnPause = {} // Synthetic finalization is supplied explicitly below.
        let transport = LocalTransport(language: .de, framing: .utterance)
        transport.onEvent = { event in
            if case .envelope(let envelope) = event, case .transcript(let segment) = envelope.event {
                session.receive(segment, hasAcousticSupport: true)
            }
        }
        transport.heard("Schalte das Licht rot. Danach warte.", isFinal: false, audioEnd: 0)
        transport.heard("Schalte das Licht nicht rot. Danach warte.", isFinal: false, audioEnd: 0)
        session.heardQuiet(for: 2)
        #expect(turns.isEmpty)
        transport.heard("Schalte das Licht nicht rot. Danach warte.", isFinal: true, audioEnd: 0)
        for _ in 0..<200 { if !turns.isEmpty { break }; try await Task.sleep(for: .milliseconds(5)) }
        #expect(turns == ["Schalte das Licht nicht rot. Danach warte."])
        #expect(session.pending.isEmpty, "no external tools or permissions exist in this fixture")
    }
}

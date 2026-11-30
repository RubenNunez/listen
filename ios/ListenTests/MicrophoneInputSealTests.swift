import Foundation
import Testing
@testable import Listen

@Suite struct MicrophoneInputSealTests {
    private func part(_ id: UInt64, final: Bool = false, revision: Int = 1,
                      text: String = "A synthetic request", start: UInt64 = 0, end: UInt64 = 1_000) -> TranscriptSegment {
        .init(segmentID: id, isFinal: final, revision: revision, voice: nil, speaker: .unknown,
              text: text, startMs: start, endMs: end)
    }

    @Test func onlyProviderFinalsCoveringEveryOriginalPartCanComplete() throws {
        let first = part(1, final: true, text: "Turn off the synthetic lamps."),
            constraint = part(2, text: "No, only in the demo room", start: 1_000, end: 2_000),
            final = part(2, final: true, revision: 2, text: "No, only in the demo room.", start: 1_000, end: 2_200)
        let result = MicrophoneInputSeal(outcome: .finalized, throughMs: 2_300, segments: [final])
        let completed = try #require(result.completing([first, constraint], borrowedPrefix: false))
        #expect(completed == [first, final])
        #expect(result.completing([first, constraint], borrowedPrefix: true) == nil)
        #expect(MicrophoneInputSeal(outcome: .finalized, throughMs: 2_300).completing([first, constraint], borrowedPrefix: false) == nil)
    }

    @Test func timeoutErrorsAndProvisionalResultsNeverAuthenticateInput() {
        for outcome in [MicrophoneInputSeal.Outcome.timedOut, .failed, .cancelled, .unsupported] {
            #expect(MicrophoneInputSeal(outcome: outcome, throughMs: 2_000,
                segments: [part(1, final: true, revision: 2)]).completing([part(1)], borrowedPrefix: false) == nil)
        }
        #expect(MicrophoneInputSeal(outcome: .finalized, throughMs: 2_000,
            segments: [part(1, revision: 2)]).completing([part(1)], borrowedPrefix: false) == nil)
    }

    @Test func truncatedRangesUnknownPartsAndOldRevisionsAreRejected() {
        let original = [part(1, start: 100, end: 1_000)]
        let invalid = [part(1, final: true, revision: 2, start: 200),
                       part(1, final: true, revision: 2, start: 100, end: 900),
                       part(1, final: true, revision: 2, start: 100, end: 2_001),
                       part(1, final: true, revision: 1, start: 100),
                       part(99, final: true, revision: 2)]
        for update in invalid {
            #expect(MicrophoneInputSeal(outcome: .finalized, throughMs: 2_000,
                segments: [update]).completing(original, borrowedPrefix: false) == nil)
        }
        let valid = part(1, final: true, revision: 2, start: 100)
        #expect(MicrophoneInputSeal(outcome: .finalized, throughMs: 2_000,
            segments: [valid, part(99, final: true)]).completing(original, borrowedPrefix: false) == nil)
        #expect(MicrophoneInputSeal(outcome: .finalized, throughMs: 2_000,
            segments: [valid, valid]).completing(original, borrowedPrefix: false) == nil)
    }

    @Test func unknownAudioBoundsAndOversizedFinalsStayUnsubmitted() {
        #expect(MicrophoneInputSeal(outcome: .finalized, throughMs: 1_000,
            segments: [part(1, final: true, revision: 2, end: 0)]).completing([part(1, end: 0)], borrowedPrefix: false) == nil)
        #expect(MicrophoneInputSeal(outcome: .finalized, throughMs: 1_000,
            segments: [part(1, final: true, revision: 2, text: String(repeating: "x", count: 65_537))])
            .completing([part(1)], borrowedPrefix: false) == nil)
    }
}

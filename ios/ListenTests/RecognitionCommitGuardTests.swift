import Testing
@testable import Listen

@Suite struct RecognitionCommitRanges {
    @Test func aNegationRevisionOfCommittedAudioIsNotNewSpeech() {
        var guarder = RecognitionCommitGuard()
        guarder.committed(segment: 1, start: 0, end: 2000, revision: 1, text: "Set the lamp on.", turn: "1.0")
        #expect(guarder.observe(segment: 1, start: 0, end: 2000, revision: 2, text: "Do not set the lamp on.") == .changed(turns: ["1.0"]))
        #expect(guarder.observe(segment: 1, start: 0, end: 2000, revision: 3, text: "Do NOT set the lamp on!") == .replay)
    }

    @Test func staleCallbacksAndUnchangedFinalsDoNotInvalidateAnAction() {
        var guarder = RecognitionCommitGuard()
        guarder.committed(segment: 4, start: 1000, end: 3000, revision: 3, text: "Set it on.", turn: "4.0")
        #expect(guarder.observe(segment: 4, start: 1000, end: 3000, revision: 2, text: "Set it off.") == .replay)
        #expect(guarder.observe(segment: 4, start: 1000, end: 3000, revision: 4, text: "SET it on!") == .replay)
        #expect(guarder.observe(segment: 4, start: 1000, end: 2900, revision: 5, text: "Set it off.") == .changed(turns: ["4.0"]))
    }

    @Test func newerAudioAndUnknownRangesCannotBeClassifiedAsOldAudio() {
        var guarder = RecognitionCommitGuard()
        guarder.committed(segment: 1, start: 1000, end: 2000, revision: 1, text: "Explain this.", turn: "1.0")
        #expect(guarder.observe(segment: 1, start: 1000, end: 3000, revision: 2, text: "Explain this. Stop.") == .untracked)
        #expect(guarder.observe(segment: 2, start: 1000, end: 2000, revision: 2, text: "No.") == .untracked)
        #expect(guarder.observe(segment: 1, start: 0, end: 0, revision: 2, text: "Yes.") == .untracked)
        guarder.committed(segment: 1, start: 0, end: 0, revision: 2, text: "Unknown.", turn: "1.2")
        #expect(guarder.observe(segment: 1, start: 1000, end: 2000, revision: 3, text: "Different.") == .untracked)
    }

    @Test func aRewriteCanInvalidateEarlierTurnsSharingTheSameAudioSegment() {
        var guarder = RecognitionCommitGuard()
        guarder.committed(segment: 1, start: 0, end: 2000, revision: 1, text: "Explain this.", turn: "1.0")
        guarder.committed(segment: 1, start: 0, end: 3000, revision: 2, text: "Explain this. Also that.", turn: "1.2")
        #expect(guarder.observe(segment: 1, start: 0, end: 3000, revision: 3, text: "Do not explain that.") == .changed(turns: ["1.0", "1.2"]))
    }

    @Test func recognitionHistoryIsBounded() {
        var guarder = RecognitionCommitGuard()
        for id in 0..<65 {
            guarder.committed(segment: UInt64(id), start: 1000, end: 2000, revision: 1, text: "A request.", turn: "\(id).0")
        }
        #expect(guarder.observe(segment: 0, start: 1000, end: 2000, revision: 2, text: "A correction.") == .untracked)
        #expect(guarder.observe(segment: 64, start: 1000, end: 2000, revision: 2, text: "A correction.") == .changed(turns: ["64.0"]))
    }
}

import Testing
@testable import Listen

@Suite struct VoiceFollowupTests {
    private func result(_ choice: String, confidence: Double = 1, probability: Double = 1) -> String {
        let others = (1 - probability) / 2
        return "{\"answers\":{\"followup_relation\":{\"type\":\"choice\",\"choice\":\"\(choice)\",\"confidence\":\(confidence),\"probabilities\":{\"keep\":\(choice == "keep" ? probability : others),\"supersede\":\(choice == "supersede" ? probability : others),\"new_or_unclear\":\(choice == "new_or_unclear" ? probability : others)}}}}"
    }

    @Test func onlyAConfidentCompleteClassificationPreservesWork() {
        #expect(VoiceFollowup.read(result("keep")) == .keep)
        #expect(VoiceFollowup.read(result("supersede")) == .supersede)
        #expect(VoiceFollowup.read(result("keep", confidence: 0.89)) == .newOrUnclear)
        #expect(VoiceFollowup.read(result("keep", probability: 0.89)) == .newOrUnclear)
        #expect(VoiceFollowup.read("{\"answers\":{}}") == .newOrUnclear)
        #expect(VoiceFollowup.read(result("keep").replacingOccurrences(of: "\"keep\":1.0", with: "\"keep\":1.0,\"keep\":1.0")) == .newOrUnclear)
        #expect(VoiceFollowup.read(String(repeating: "x", count: 8193)) == .newOrUnclear)
    }

    @Test func stopsAndNegativeConstraintsCannotBeKeptAsEncouragement() {
        for text in ["Stop", "Nein, nicht die erste.", "Do not turn it on.", "without changing the lamp", "instead choose B"] {
            #expect(!VoiceFollowup.mayPreserve(text))
        }
        for text in ["Faster, please.", "Is the same task ready?", "Bitte beeil dich."] {
            #expect(VoiceFollowup.mayPreserve(text))
        }
    }
}

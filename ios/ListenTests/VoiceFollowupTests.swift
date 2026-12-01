import Testing
@testable import Listen

@Suite struct VoiceFollowupTests {
    private func result(_ choice: String, confidence: Double = 1, probability: Double = 1) -> String {
        let others = (1 - probability) / 3
        let probabilities = ["keep", "incidental", "supersede", "new_or_unclear"]
            .map { "\"\($0)\":\($0 == choice ? probability : others)" }.joined(separator: ",")
        return "{\"answers\":{\"followup_relation\":{\"type\":\"choice\",\"choice\":\"\(choice)\",\"confidence\":\(confidence),\"probabilities\":{\(probabilities)}}}}"
    }

    @Test func incidentalRequiresTheSameCompleteHighConfidenceContract() {
        #expect(VoiceFollowup.read(result("incidental")) == .incidental)
        #expect(VoiceFollowup.read(result("incidental")).preservesWork)
        #expect(!VoiceFollowup.read(result("incidental", confidence: 0.89)).preservesWork)
        #expect(!VoiceFollowup.read(result("incidental", probability: 0.89)).preservesWork)
        #expect(VoiceFollowup.read(result("incidental").replacingOccurrences(of: "\"incidental\":1.0", with: "\"incidental\":1.0,\"incidental\":1.0")) == .newOrUnclear)
        // Older/incomplete contracts cannot accidentally preserve a new relation.
        #expect(VoiceFollowup.read(result("incidental").replacingOccurrences(of: "\"incidental\":1.0,", with: "")) == .newOrUnclear)
        #expect(!VoiceFollowup.Relation.supersede.preservesWork && !VoiceFollowup.Relation.newOrUnclear.preservesWork)
    }

    @Test func nativeAcknowledgementMustBeTheEntireUtterance() {
        for text in ["Okay.", "YES!", "Ja, genau."] {
            #expect(VoiceFollowup.isApprovalAcknowledgement(text))
        }
        for text in ["", "No", "Okay, not that one.", "Yes, use B.", "Yes 2", "Okay? Switch it off.", "y\u{200b}es"] {
            #expect(!VoiceFollowup.isApprovalAcknowledgement(text))
        }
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

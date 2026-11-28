import Foundation
import Testing
@testable import Listen

@Suite struct VoiceRoutingFallbackMetadata {
    @Test func completedUncertainDecisionsStillRejectWithoutClaimingAnOutage() throws {
        for raw in [
            #"{"answers":{"complexity":{"type":"choice","choice":"sol","confidence":0.4,"probabilities":{"luna":0.3,"sol":0.6,"astra":0.1}}}}"#,
            #"{"answers":{"complexity":{"type":"choice","choice":"sol","confidence":0.9,"probabilities":{"luna":0.3,"sol":0.6,"astra":0.1}}}}"#
        ] {
            #expect(throws: MCPFailure.invalidResponse) { try VoiceTaskPlan.read(raw, hintCount: 0, fillerCount: 0) }
            let reason = VoiceRoutingFallback.rejectedDecision(raw)
            #expect(reason == .lowConfidence)
            #expect(VoiceRoutingFallback.fields(model: "synthetic-main", reason: reason) == [
                "state": "fallback", "state_reason": "low_confidence", "fallback_model": "synthetic-main"])
        }
    }

    @Test func theExistingPointSevenBoundaryAndPermissionsAreUnchanged() throws {
        let raw = #"{"answers":{"complexity":{"type":"choice","choice":"sol","confidence":0.7,"probabilities":{"luna":0.2,"sol":0.7,"astra":0.1}}}}"#
        let plan = try VoiceTaskPlan.read(raw, hintCount: 0, fillerCount: 0)
        #expect(plan.tier == .sol && plan.usesTools && plan.usesWeb)
        #expect(plan.hint == nil && plan.filler == nil)
        let below = raw.replacingOccurrences(of: #""confidence":0.7"#, with: #""confidence":0.699"#)
        #expect(throws: MCPFailure.invalidResponse) { try VoiceTaskPlan.read(below, hintCount: 0, fillerCount: 0) }
    }

    @Test func invalidSchemasDuplicatesAndDistributionsAreNotLowConfidence() {
        for raw in ["{}", "not JSON",
                    #"{"answers":{"complexity":{"type":"choice","choice":"unknown","confidence":0.4,"probabilities":{"luna":0.3,"sol":0.6,"astra":0.1}}}}"#,
                    #"{"answers":{"complexity":{"type":"choice","choice":"sol","confidence":-0.1,"probabilities":{"luna":0.3,"sol":0.6,"astra":0.1}}}}"#,
                    #"{"answers":{"complexity":{"type":"choice","choice":"sol","confidence":0.4,"probabilities":{"luna":0.3,"sol":0.6,"astra":0.9}}}}"#,
                    #"{"answers":{"complexity":{"type":"choice","choice":"luna","confidence":0.4,"probabilities":{"luna":0.3,"sol":0.6,"astra":0.1}}}}"#,
                    #"{"answers":{},"answers":{}}"#] {
            #expect(VoiceRoutingFallback.rejectedDecision(raw) == .invalidResponse)
        }
        #expect(VoiceRoutingFallback.rejectedDecision(String(repeating: "x", count: 16_385)) == .responseTooLarge)
    }

    @Test func requestConfigurationAndCancellationReasonsStayDistinct() {
        #expect(VoiceRoutingFallback.fields(model: "synthetic", reason: .requestFailed)["state"] == "unavailable")
        #expect(VoiceRoutingFallback.fields(model: "synthetic", reason: .reviewerNotConfigured)["state_reason"] == "reviewer_not_configured")
        #expect(VoiceRoutingFallback.fields(model: "synthetic", reason: .selectedModelNotConfigured)["state"] == "model_unavailable")
        #expect(VoiceRoutingFallback.fields(model: "synthetic", reason: .cancelled)["state"] == "cancelled")
        #expect(VoiceRoutingFallback.fields(model: "synthetic", reason: .invalidResponse)["state_reason"] == "invalid_response")
    }
}

import Foundation
import Testing
@testable import Listen

@Suite struct VoiceTraceMetadata {
    @Test func interleavedResponsesAndLateFeedbackKeepTheirOriginalTurn() {
        var trace = VoiceTrace()
        trace.response("answer-a", turn: "turn-a", purpose: "answer")
        trace.request("fast-a", response: "answer-a", purpose: "voice-fast")
        trace.response("answer-b", turn: "turn-b", purpose: "answer")
        trace.response("late-a", turn: nil, parent: "answer-a", purpose: "tool_feedback", operation: "operation-a")
        let late = trace.fields("voice_reply", ["response": "late-a", "text": "Observed result."], session: "session")
        #expect(late["turn_id"] as? String == "turn-a")
        #expect(late["parent_response_id"] as? String == "answer-a")
        #expect(late["operation_id"] as? String == "operation-a")
        #expect(late["response_purpose"] as? String == "tool_feedback")
        #expect(late["response"] as? String == "late-a" && late["response_id"] as? String == "late-a")
        let usage = trace.fields("usage", ["request_id": "fast-a", "response": "Generated text, not an ID."], session: "session")
        #expect(usage["response_id"] as? String == "answer-a" && usage["turn_id"] as? String == "turn-a")
        #expect(usage["response_purpose"] as? String == "voice-fast")
        #expect(usage["response"] as? String == "Generated text, not an ID.")
    }

    @Test func evictedOrUnknownIdentitiesNeverBorrowTheNewestTurn() {
        var trace = VoiceTrace(maximumContexts: 2)
        trace.response("old", turn: "old-turn", purpose: "answer")
        trace.response("new", turn: "new-turn", purpose: "answer")
        trace.response("new-child", turn: nil, parent: "new", purpose: "task_reply")
        let old = trace.fields("voice_playback", ["response": "old", "state": "cancelled"], session: "s")
        #expect(old["turn_id"] == nil && old["response_id"] as? String == "old")
        let unknown = trace.fields("usage", ["request_id": "unregistered", "response": "new"], session: "s")
        #expect(unknown["response_id"] == nil && unknown["turn_id"] == nil)
        let child = trace.fields("voice_playback", ["response": "new-child", "state": "scheduled"], session: "s")
        #expect(child["turn_id"] as? String == "new-turn")
        #expect(child["state_kind"] as? String == "scheduled")
    }

    @Test func operationDetailsAreBoundedWithoutChangingTheResultOrLegacyFields() throws {
        let original = String(repeating: "\"\nÄ", count: 1000)
        let result = ConversationOperationState.succeeded(detail: original)
        let fields = VoiceTrace.operation(result)
        #expect(fields["state_kind"] as? String == "succeeded")
        #expect((fields["detail"] as? String)?.count == VoiceTrace.maximumDetailCharacters)
        #expect(fields["detail_truncated"] as? Bool == true)
        #expect((fields["state"] as? String)?.hasPrefix("succeeded(detail:") == true)
        #expect(try JSONSerialization.data(withJSONObject: fields).count < 16000)
        #expect(result == .succeeded(detail: original), "trace bounds cannot modify an execution result")
        #expect(VoiceTrace.operation(.failed(detail: "short"))["detail_truncated"] as? Bool == false)
        #expect(VoiceTrace.operation(.outcomeUnknown(.routeLost))["state_reason"] as? String == "route_lost")
        #expect(VoiceTrace.operation(.outcomeUnknown(.timedOut))["state_kind"] as? String == "outcome_unknown")
        #expect(VoiceTrace.operation(.cancelledBeforeDispatch(.withdrawn))["state_reason"] as? String == "withdrawn")
        #expect(VoiceTrace.operation(.cancelledBeforeDispatch(.denied))["state_kind"] as? String == "cancelled_before_dispatch")
    }

    @Test func commitAndAudioStatesRemainDistinctAndDoNotInventSoundMeasurements() {
        let trace = VoiceTrace()
        let committed = trace.fields("voice_user", ["turn": "t", "state_kind": "committed"], session: "s")
        #expect(committed["turn_id"] as? String == "t" && committed["trace_schema"] as? Int == 1)
        #expect(committed["session_id"] as? String == "s")
        let audio = trace.fields("voice_playback", ["response": "r", "state": "scheduled",
            "audio": "scheduled at the player, not measured as sound"], session: "s")
        #expect(audio["state"] as? String == "scheduled" && audio["state_kind"] as? String == "scheduled")
        #expect(audio["acoustic_started_at"] == nil && audio["turn_id"] == nil)
    }
}

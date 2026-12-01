import Testing
@testable import Listen

@Suite struct VoiceOperationContinuityTests {
    private var original: ConversationOperationRequest {
        .init(id: .init("first"), capability: .init("synthetic.action"), arguments: ["level": .integer(2)])
    }
    private var repeated: ConversationOperationRequest {
        .init(id: .init("second"), capability: .init("synthetic.action"), arguments: ["level": .integer(2)])
    }

    @Test func onlyAnIdenticalDifferentOperationAlreadyDispatchedIsLinked() {
        let first = ConversationOperation(request: original, state: .dispatched)
        #expect(VoiceOperationContinuity.inFlight(matching: repeated, operations: [first]) == original.id)
        #expect(VoiceOperationContinuity.inFlight(matching: original, operations: [first]) == nil)
        #expect(first.state == .dispatched && first.grant == nil, "selection cannot manufacture or modify a grant")
    }

    @Test func completedFailedUnknownAndUnsentWorkNeverMasqueradeAsInFlight() {
        let states: [ConversationOperationState] = [.proposed, .awaitingAuthorization,
            .succeeded(detail: "Observed."), .failed(detail: "Rejected."), .outcomeUnknown(.routeLost),
            .outcomeUnknown(.timedOut), .cancelledBeforeDispatch(.denied), .cancelledBeforeDispatch(.withdrawn)]
        for state in states {
            #expect(VoiceOperationContinuity.inFlight(matching: repeated,
                operations: [.init(request: original, state: state)]) == nil)
        }
    }

    @Test func differentCapabilitiesArgumentsAndArrayOrderRemainDistinct() {
        let first = ConversationOperation(request: original, state: .dispatched)
        let changed: [ConversationOperationRequest] = [
            .init(id: repeated.id, capability: .init("synthetic.other"), arguments: original.arguments),
            .init(id: repeated.id, capability: original.capability, arguments: ["level": .integer(3)]),
            .init(id: repeated.id, capability: original.capability, arguments: ["level": .string("2")]),
            .init(id: repeated.id, capability: original.capability, arguments: [:])]
        for request in changed { #expect(VoiceOperationContinuity.inFlight(matching: request, operations: [first]) == nil) }
        let a = ConversationOperationRequest(id: original.id, capability: original.capability,
            arguments: ["values": .array([.integer(1), .integer(2)])])
        let b = ConversationOperationRequest(id: repeated.id, capability: original.capability,
            arguments: ["values": .array([.integer(2), .integer(1)])])
        #expect(VoiceOperationContinuity.inFlight(matching: b, operations: [.init(request: a, state: .dispatched)]) == nil)
    }
}

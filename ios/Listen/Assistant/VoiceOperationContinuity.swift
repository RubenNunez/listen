import Foundation

/// Exact in-flight identity only. Never reuses a grant, repeats an action, treats a
/// failed/unknown result as success, or guesses that different arguments mean the same thing.
enum VoiceOperationContinuity {
    static func inFlight(matching request: ConversationOperationRequest,
                         operations: [ConversationOperation]) -> ConversationOperationID? {
        operations.first {
            $0.id != request.id && $0.state == .dispatched
                && $0.request.capability == request.capability
                && $0.request.arguments == request.arguments
        }?.id
    }
}

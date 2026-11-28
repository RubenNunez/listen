import Foundation

/// Recording metadata only. Never used to authorize, route, retry, or deliver work.
/// Keep the lineage of late results without borrowing the most recent user's turn.
struct VoiceTrace {
    private struct Context {
        var response: String
        var turn: String?
        var parent: String?
        var purpose: String
        var operation: String?
    }
    private var contexts: [String: Context] = [:]
    private var order: [String] = []
    let maximumContexts: Int
    static let maximumDetailCharacters = 1024

    init(maximumContexts: Int = 512) { self.maximumContexts = max(1, maximumContexts) }

    mutating func response(_ id: String, turn: String?, parent: String? = nil,
                           purpose: String, operation: String? = nil) {
        remember(id, .init(response: id, turn: turn ?? parent.flatMap { contexts[$0]?.turn },
                           parent: parent, purpose: purpose, operation: operation))
    }

    mutating func request(_ id: String, response: String, purpose: String) {
        let parent = contexts[response]
        remember(id, .init(response: response, turn: parent?.turn, parent: parent?.parent,
                           purpose: purpose, operation: parent?.operation))
    }

    private mutating func remember(_ id: String, _ context: Context) {
        guard !id.isEmpty, id.count <= 256 else { return }
        if contexts[id] == nil { order.append(id) }
        contexts[id] = context
        while order.count > maximumContexts { contexts.removeValue(forKey: order.removeFirst()) }
    }

    func fields(_ kind: String, _ original: [String: Any], session: String) -> [String: Any] {
        var fields = original
        fields["trace_schema"] = 1
        fields["session_id"] = session
        if let turn = original["turn"] as? String { fields["turn_id"] = turn }
        // In usage, legacy `response` is generated TEXT, not an identity.
        let response = kind == "usage" ? nil : original["response"] as? String
        let key = response ?? original["request_id"] as? String
        if let response { fields["response_id"] = response }
        if let key, let context = contexts[key] {
            fields["response_id"] = context.response
            fields["turn_id"] = context.turn
            fields["parent_response_id"] = context.parent
            fields["response_purpose"] = context.purpose
            if let operation = context.operation { fields["operation_id"] = operation }
        }
        if fields["state_kind"] == nil, let state = original["state"] as? String,
           state.count <= 64, state.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_") }) {
            fields["state_kind"] = state
        }
        return fields
    }

    /// Legacy `state` is retained, but its embedded detail is bounded too. New readers
    /// use state_kind/detail and never parse Swift's debug-description grammar.
    static func operation(_ state: ConversationOperationState) -> [String: Any] {
        var fields: [String: Any] = [:]
        var legacy = state
        switch state {
        case .proposed: fields["state_kind"] = "proposed"
        case .awaitingAuthorization: fields["state_kind"] = "awaiting_authorization"
        case .dispatched: fields["state_kind"] = "dispatched"
        case .succeeded(let detail), .failed(let detail):
            let bounded = String(detail.prefix(maximumDetailCharacters))
            fields["state_kind"] = { if case .succeeded = state { "succeeded" } else { "failed" } }()
            fields["detail"] = bounded
            fields["detail_truncated"] = bounded.count != detail.count
            if case .succeeded = state { legacy = .succeeded(detail: bounded) }
            else { legacy = .failed(detail: bounded) }
        case .cancelledBeforeDispatch(let reason):
            fields["state_kind"] = "cancelled_before_dispatch"
            fields["state_reason"] = switch reason {
            case .capability: "capability"
            case .denied: "denied"
            case .withdrawn: "withdrawn"
            case .expired: "expired"
            case .sessionStopped: "session_stopped"
            case .proposerCutOff: "proposer_cut_off"
            }
        case .outcomeUnknown(let reason):
            fields["state_kind"] = "outcome_unknown"
            fields["state_reason"] = reason == .routeLost ? "route_lost" : "timed_out"
        }
        fields["state"] = String(describing: legacy)
        return fields
    }
}

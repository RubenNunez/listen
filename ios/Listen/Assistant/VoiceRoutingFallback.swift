import Foundation

/// Diagnostic metadata only: never selects a model, changes a threshold or grants access.
enum VoiceRoutingFallback {
    enum Reason: String, Sendable {
        case lowConfidence = "low_confidence"
        case invalidResponse = "invalid_response"
        case responseTooLarge = "response_too_large"
        case requestFailed = "request_failed"
        case reviewerNotConfigured = "reviewer_not_configured"
        case selectedModelNotConfigured = "selected_model_not_configured"
        case cancelled
    }

    static func fields(model: String, reason: Reason) -> [String: String] {
        let state: String
        switch reason {
        case .lowConfidence, .invalidResponse, .responseTooLarge: state = "fallback"
        case .requestFailed, .reviewerNotConfigured: state = "unavailable"
        case .selectedModelNotConfigured: state = "model_unavailable"
        case .cancelled: state = "cancelled"
        }
        return ["state": state, "state_reason": reason.rawValue, "fallback_model": model]
    }

    /// Called only AFTER the unchanged decision parser rejects a completed response.
    /// Malformed distributions are not relabelled as legitimate uncertainty.
    static func rejectedDecision(_ raw: String) -> Reason {
        let data = Data(raw.utf8)
        guard data.count <= 16_384 else { return .responseTooLarge }
        let allowed: Set<String> = ["luna", "sol", "astra"]
        guard (try? HarnessJSON.checkUniqueKeys(data)) != nil,
              let root = try? JSONDecoder().decode(HarnessValue.self, from: data),
              let choice = root.object?["answers"]?.object?["complexity"]?.object,
              choice["type"]?.string == "choice", let selected = choice["choice"]?.string, allowed.contains(selected),
              let confidence = choice["confidence"]?.numeric, confidence.isFinite, (0...1).contains(confidence),
              let probabilities = choice["probabilities"]?.object, Set(probabilities.keys) == allowed,
              let probability = probabilities[selected]?.numeric else { return .invalidResponse }
        let values = probabilities.values.compactMap(\.numeric)
        guard values.count == probabilities.count, values.allSatisfy({ $0.isFinite && (0...1).contains($0) }),
              abs(values.reduce(0, +) - 1) <= 0.03,
              probability >= (values.max() ?? 0) - 0.001 else { return .invalidResponse }
        return confidence < VoiceTaskPlan.minimumTierConfidence || probability < VoiceTaskPlan.minimumTierConfidence
            ? .lowConfidence : .invalidResponse
    }
}

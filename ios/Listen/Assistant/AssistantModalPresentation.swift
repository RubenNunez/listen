import Foundation

/// One native sheet at a time. A decision closes its sheet before the next queued action
/// can appear, so a second tap can never confirm a different request in the same place.
struct AssistantModalPresentation {
    enum Destination: Identifiable, Equatable {
        case settings
        case approval(ConversationOperationRequest)

        var id: String {
            switch self {
            case .settings: "settings"
            case .approval(let request): "approval:" + request.id.rawValue
            }
        }
    }

    private(set) var sheet: Destination?
    private(set) var dismissing = false
    private var appeared = false

    mutating func didAppear(_ destination: Destination) {
        guard sheet == destination else { return }
        appeared = true
    }

    mutating func reconcile(pending: [ConversationOperationRequest], active: Bool) {
        guard active else { dismiss(); return }
        if case .approval(let shown) = sheet, !pending.contains(shown) {
            // Withdrawal is not an owner denial. In particular a recognition correction
            // must not leave an old action on screen, or transfer approval to new arguments.
            dismiss()
        }
        guard sheet == nil, !dismissing, let first = pending.first else { return }
        sheet = .approval(first)
    }

    mutating func showSettings(pending: [ConversationOperationRequest], active: Bool) {
        reconcile(pending: pending, active: active)
        guard active, sheet == nil, !dismissing else { return }
        sheet = .settings
    }

    mutating func dismiss() {
        guard sheet != nil else { return }
        sheet = nil
        // A request can be withdrawn before SwiftUI presents it. In that case there is
        // no visible decision to protect and no dismissal callback to wait for.
        dismissing = appeared
        appeared = false
    }

    /// The caller still uses the session's existing authorization adapter. This only checks
    /// that the visible immutable request is the one the person is deciding about.
    mutating func beginDecision(_ request: ConversationOperationRequest,
                                pending: [ConversationOperationRequest], active: Bool) -> Bool {
        guard active, sheet == .approval(request), pending.contains(request) else { return false }
        dismiss()
        return true
    }

    mutating func didDismiss(pending: [ConversationOperationRequest], active: Bool) {
        dismissing = false
        reconcile(pending: pending, active: active)
    }
}

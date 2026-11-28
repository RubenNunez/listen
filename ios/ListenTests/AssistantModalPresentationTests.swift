import Testing
@testable import Listen

@Suite struct AssistantModalPresentationTests {
    private let first = ConversationOperationRequest(id: .init("first"), capability: .init("demo.action"),
                                                     arguments: ["target": .string("First")])
    private let second = ConversationOperationRequest(id: .init("second"), capability: .init("demo.action"),
                                                      arguments: ["target": .string("Second")])

    @Test func aPendingActionAppearsWithoutNeedingToScrollTheConversation() {
        var modal = AssistantModalPresentation()
        modal.reconcile(pending: [first], active: true)
        modal.didAppear(.approval(first))
        #expect(modal.sheet == .approval(first))
    }

    @Test func aSecondTapCannotApproveTheNextQueuedAction() {
        var modal = AssistantModalPresentation()
        modal.reconcile(pending: [first, second], active: true)
        modal.didAppear(.approval(first))
        let decision1 = modal.beginDecision(first, pending: [first, second], active: true)
        #expect(decision1)
        modal.reconcile(pending: [second], active: true)
        #expect(modal.sheet == nil)
        let decision2 = modal.beginDecision(first, pending: [second], active: true)
        #expect(!decision2)
        let decision3 = modal.beginDecision(second, pending: [second], active: true)
        #expect(!decision3)
        modal.didDismiss(pending: [second], active: true)
        #expect(modal.sheet == .approval(second))
    }

    @Test func revisedArgumentsMustBeShownAgainBeforeAnyDecision() {
        var modal = AssistantModalPresentation()
        modal.reconcile(pending: [first], active: true)
        modal.didAppear(.approval(first))
        var revision = first
        revision.arguments = ["target": .string("Changed")]
        let decision4 = modal.beginDecision(first, pending: [revision], active: true)
        #expect(!decision4)
        modal.reconcile(pending: [revision], active: true)
        #expect(modal.sheet == nil)
        modal.didDismiss(pending: [revision], active: true)
        #expect(modal.sheet == .approval(revision))
    }

    @Test func aWithdrawnActionClosesWithoutBeingReportedAsAnOwnerDenial() {
        var modal = AssistantModalPresentation()
        modal.reconcile(pending: [first], active: true)
        modal.didAppear(.approval(first))
        modal.reconcile(pending: [], active: true)
        #expect(modal.sheet == nil)
        let decision5 = modal.beginDecision(first, pending: [], active: true)
        #expect(!decision5)
        modal.didDismiss(pending: [], active: true)
        #expect(modal.sheet == nil)
        #expect(!modal.dismissing)
    }

    @Test func settingsAndApprovalNeverOpenCompetingSheets() {
        var modal = AssistantModalPresentation()
        modal.showSettings(pending: [], active: true)
        modal.didAppear(.settings)
        modal.reconcile(pending: [first], active: true)
        modal.didAppear(.approval(first))
        #expect(modal.sheet == .settings)
        modal.dismiss()
        modal.didDismiss(pending: [first], active: true)
        #expect(modal.sheet == .approval(first))
        modal.showSettings(pending: [first], active: true)
        #expect(modal.sheet == .approval(first))
    }

    @Test func pendingApprovalTakesPrecedenceOverOpeningSettings() {
        var modal = AssistantModalPresentation()
        modal.showSettings(pending: [first], active: true)
        #expect(modal.sheet == .approval(first))
    }

    @Test func stoppingDuringDismissalDoesNotReopenAnAction() {
        var modal = AssistantModalPresentation()
        modal.reconcile(pending: [first], active: true)
        modal.didAppear(.approval(first))
        let decision6 = modal.beginDecision(first, pending: [first], active: true)
        #expect(decision6)
        modal.didDismiss(pending: [second], active: false)
        #expect(modal.sheet == nil)
        let decision7 = modal.beginDecision(second, pending: [second], active: false)
        #expect(!decision7)
        modal.showSettings(pending: [], active: false)
        #expect(modal.sheet == nil)
    }

    @Test func failedPermissionPersistenceCanPresentTheStillPendingRequestAgain() {
        var modal = AssistantModalPresentation()
        modal.reconcile(pending: [first], active: true)
        modal.didAppear(.approval(first))
        let decision8 = modal.beginDecision(first, pending: [first], active: true)
        #expect(decision8)
        // The session retains pending on a persistence error. Reopening gives this request
        // fresh view state (including an unchecked standing-permission toggle).
        modal.didDismiss(pending: [first], active: true)
        #expect(modal.sheet == .approval(first))
    }
    @Test func withdrawalBeforePresentationDoesNotWaitForANonexistentDismissal() {
        var modal = AssistantModalPresentation()
        modal.reconcile(pending: [first], active: true)
        modal.reconcile(pending: [], active: true)
        #expect(!modal.dismissing)
        modal.reconcile(pending: [second], active: true)
        #expect(modal.sheet == .approval(second))
        // A delayed appearance callback from the old view cannot change the new state.
        modal.didAppear(.approval(first))
        modal.reconcile(pending: [], active: true)
        #expect(!modal.dismissing)
    }

}

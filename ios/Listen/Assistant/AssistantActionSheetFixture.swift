#if DEBUG
import SwiftUI

/// Pure rendering and interaction fixture: no gateway, model, microphone or device access.
struct AssistantActionSheetFixture: View {
    @State private var modal = AssistantModalPresentation()
    @State private var pending = (1...2).map { index in
        ConversationOperationRequest(id: .init("synthetic-\(index)"), capability: .init("synthetic.action"),
            arguments: ["target": .string("Synthetic target \(index)"),
                        "description": .string(String(repeating: "Synthetic details. ", count: 80))])
    }
    @State private var decisions: [String] = []
    @State private var preempted = false
    @Environment(\.dynamicTypeSize) private var typeSize
    private var fixtureTypeSize: DynamicTypeSize {
        ProcessInfo.processInfo.arguments.contains("UICTContentSizeCategoryAccessibilityXXXL") ? .accessibility5 : typeSize
    }

    var body: some View {
        ScrollView {
            VStack {
                Text("Synthetic conversation").font(.title)
                Text(String(repeating: "Synthetic long conversation. ", count: 200))
                Text(decisions.joined(separator: ", ")).accessibilityIdentifier("fixture.decisions")
            }.padding(24)
        }
        .onChange(of: pending, initial: true) { _, value in
            if !preempted, ProcessInfo.processInfo.arguments.contains("-preemptActionBeforePresentation") {
                preempted = true
                modal.reconcile(pending: value, active: true)
                modal.reconcile(pending: [], active: true)
                pending = Array(value.dropFirst())
                modal.reconcile(pending: pending, active: true)
            } else {
                modal.reconcile(pending: value, active: true)
            }
        }
        .sheet(item: Binding(get: { modal.sheet }, set: { if $0 == nil { modal.dismiss() } }), onDismiss: {
            modal.didDismiss(pending: pending, active: true)
        }) { destination in
            if case .approval(let request) = destination {
                AssistantActionSheet(request: request, tool: nil, service: "Synthetic service", language: .de,
                    allow: { remember in decide(request, allow: true, remember: remember) },
                    deny: { decide(request, allow: false, remember: false) })
                .id(request.id)
                .environment(\.dynamicTypeSize, fixtureTypeSize)
                .presentationDetents(fixtureTypeSize.isAccessibilitySize ? [.large] : [.medium, .large])
                .interactiveDismissDisabled()
                .onAppear { modal.didAppear(destination) }
            }
        }
    }

    private func decide(_ request: ConversationOperationRequest, allow: Bool, remember: Bool) {
        guard modal.beginDecision(request, pending: pending, active: true) else { return }
        decisions.append("\(request.id.rawValue):\(allow ? "allow" : "deny"):\(remember)")
        pending.removeAll { $0.id == request.id }
    }
}
#endif

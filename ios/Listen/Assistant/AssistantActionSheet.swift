import SwiftUI

/// Action details may scroll; the decision buttons stay outside that scroll view.
struct AssistantActionSheet: View {
    let request: ConversationOperationRequest
    let tool: MCPTool?
    /// The owner's name for the connection that runs the tool.
    let service: String?
    let language: Language
    var canConfirm = true
    let allow: (Bool) -> Void
    let deny: () -> Void
    @State private var expanded = false
    @State private var alwaysAllow = false
    @State private var deciding = false
    @Environment(\.dynamicTypeSize) private var typeSize

    private var german: Bool { language == .de }
    private var title: String { ActionConfirmationPresentation.heading(for: tool, language: language) }
    private var target: String { ActionConfirmationPresentation.service(service, language: language) }
    private var fields: [ActionConfirmationPresentation.Field] {
        ActionConfirmationPresentation.fields(request.arguments, tool: tool, language: language)
    }

    var body: some View {
        VStack(spacing: 0) {
            Text(german ? "Aktion bestätigen" : "Confirm action")
                .font(.headline).padding(24)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("assistant.action.request." + request.id.rawValue)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    HStack(alignment: .top, spacing: 14) {
                        Image(systemName: "checkmark.shield")
                            .font(.system(size: 21, weight: .medium))
                            .frame(width: 48, height: 48)
                            .background(.primary.opacity(0.06), in: .rect(cornerRadius: 15))
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 6) {
                            Text(german ? "BESTÄTIGUNG" : "CONFIRMATION")
                                .font(.system(size: 10, weight: .semibold)).tracking(1.5).foregroundStyle(.secondary)
                            Text(verbatim: title).font(.title3.weight(.semibold)).fixedSize(horizontal: false, vertical: true)
                            Text(target).font(.subheadline).foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(fields) { field in
                            LabeledContent {
                                Text(verbatim: field.value).multilineTextAlignment(.trailing)
                                    .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                            } label: {
                                Text(verbatim: field.label).foregroundStyle(.secondary)
                            }
                            .font(.subheadline)
                        }
                        if fields.isEmpty {
                            Text(german ? "Ohne Angaben" : "No arguments").font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                    Text(german ? "Zum Ändern abbrechen und die Anfrage neu formulieren." : "Cancel to change the request.")
                        .font(.caption).foregroundStyle(.secondary)
                    DisclosureGroup(isExpanded: $expanded) {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(request.capability.rawValue).fontWeight(.medium)
                            Text(String(decoding: (try? JSONEncoder().encode(request.arguments.mapValues(\.harness))) ?? Data(), as: UTF8.self))
                        }
                        .font(.caption.monospaced()).textSelection(.enabled).padding(.top, 8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    } label: {
                        Text(german ? "Details zur Aktion" : "Action details")
                    }
                    .font(.caption).foregroundStyle(.secondary)
                    VStack(alignment: .leading, spacing: 8) {
                        Toggle(german ? "Für dieses Werkzeug immer erlauben" : "Always allow this tool", isOn: $alwaysAllow)
                            .font(.subheadline).toggleStyle(.switch)
                            .accessibilityIdentifier("assistant.action.alwaysAllow")
                        if alwaysAllow {
                            Text(german
                                 ? "Gilt für alle Ziele von \(request.capability.rawValue) auf diesem Gerät. Änderbar unter Einstellungen → Connections."
                                 : "Applies to every target of \(request.capability.rawValue) on this device. Change it in Settings → Connections.")
                                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                .padding(24)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollBounceBehavior(.basedOnSize)
            .accessibilityIdentifier("assistant.action.details")
            Divider()
            decisionButtons
                .padding(.horizontal, 24).padding(.vertical, 16)
                .background(.regularMaterial)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("assistant.action.card")
        .accessibilityAction(.escape) { choose(allow: false) }
    }

    private var decisionButtons: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 12)) : AnyLayout(HStackLayout(spacing: 12))
        return layout {
            Button(role: .cancel) { choose(allow: false) } label: {
                Text(german ? "Abbrechen" : "Cancel").frame(maxWidth: .infinity, minHeight: 28)
            }
            .buttonStyle(.bordered).accessibilityIdentifier("assistant.action.deny")
            .accessibilityHint(german ? "Führt die Aktion nicht aus. Du kannst die Anfrage anschließend ändern."
                                     : "Does not run the action. You can then change the request.")
            Button { choose(allow: true) } label: {
                Text(german ? "Bestätigen" : "Confirm").frame(maxWidth: .infinity, minHeight: 28)
            }
            .listenPrimaryAction().accessibilityIdentifier("assistant.action.allow")
            .disabled(!canConfirm)
        }
        .controlSize(.large).buttonBorderShape(.capsule)
        .disabled(deciding)
    }

    private func choose(allow approved: Bool) {
        guard !deciding else { return }
        deciding = true
        if approved { allow(alwaysAllow) } else { deny() }
    }
}


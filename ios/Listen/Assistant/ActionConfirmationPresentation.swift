import Foundation

/// A display-only projection. The original typed arguments remain the gateway's
/// decision data, and the confirmation's details retain their exact JSON form.
///
/// It knows no particular service: labels come from the tool's own schema (MCP display
/// metadata), values are shown as the literal data that will be sent.
enum ActionConfirmationPresentation {
    static func heading(for tool: MCPTool?, language: Language) -> String {
        guard let tool else { return language == .de ? "Aktion ausführen?" : "Allow this action?" }
        return language == .de ? "„\(tool.displayName)“ ausführen?" : "Allow “\(tool.displayName)”?"
    }

    /// Which connection acts, by the name its owner gave it in Settings.
    static func service(_ name: String?, language: Language) -> String {
        guard let name = MCPTool.displayLabel(name) else {
            return language == .de ? "Prüfe die Angaben." : "Check the details."
        }
        return language == .de ? "Dienst: \(name)" : "Service: \(name)"
    }

    struct Field: Identifiable, Equatable {
        let key: String
        let label: String
        let value: String
        var id: String { key }
    }

    /// Every supplied argument: the tool's required fields in their declared order, then the rest by key.
    static func fields(_ arguments: [String: ConversationValue], tool: MCPTool?, language: Language) -> [Field] {
        let properties = tool?.inputSchema["properties"]?.object ?? [:]
        var leading: [String] = []
        if case .array(let names)? = tool?.inputSchema["required"] {
            for name in names.compactMap(\.string) where arguments[name] != nil && !leading.contains(name) { leading.append(name) }
        }
        let keys = leading + arguments.keys.filter { !leading.contains($0) }.sorted()
        return keys.compactMap { key in
            arguments[key].map { value in
                let label = MCPTool.displayLabel(properties[key]?.object?["title"]?.string) ?? readable(key)
                return Field(key: key, label: label, value: Self.value(value, language: language))
            }
        }
    }

    static func value(_ value: ConversationValue, language: Language) -> String {
        let german = language == .de
        switch value {
        case .string(let text): return text.isEmpty ? (german ? "Leer" : "Empty") : text
        case .integer(let value): return String(value)
        case .number(let value): return String(value)
        case .boolean(let value): return german ? (value ? "Ja" : "Nein") : (value ? "Yes" : "No")
        case .array(let values):
            if values.isEmpty { return german ? "Keine Einträge" : "No entries" }
            return values.map { Self.value($0, language: language) }.joined(separator: ", ")
        }
    }

    /// A field without a schema title: its key with spaces, as a last resort.
    private static func readable(_ key: String) -> String {
        let words = key.replacingOccurrences(of: "_", with: " ")
        return words.prefix(1).uppercased() + words.dropFirst()
    }
}

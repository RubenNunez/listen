import Foundation

/// Artifact facts only. Reading this report must not load topics, credentials,
/// speech models or audio services, or infer capabilities from a newer local app.
struct CLIDiagnostics {
    static let topicProtocol = 1
    let info: [String: Any]

    init(info: [String: Any] = Bundle.main.infoDictionary ?? [:]) { self.info = info }

    private func token(_ key: String) -> String? {
        guard let value = info[key] as? String, !value.isEmpty, value.utf8.count <= 80,
              value.unicodeScalars.allSatisfy({ CharacterSet.alphanumerics.contains($0) || "._-".unicodeScalars.contains($0) }) else { return nil }
        return value
    }

    var fields: [String: Any] {
        let revision = token("ListenSourceRevision").flatMap { value -> String? in
            guard [40, 64].contains(value.count), value.allSatisfy({ $0.isASCII && $0.isHexDigit }) else { return nil }
            return value.lowercased()
        }
        let dirty: Bool? = switch info["ListenSourceDirty"] as? String {
        case "true": true
        case "false": false
        default: nil
        }
        let declared = info["ListenCommandLineVersion"] as? Int
        #if targetEnvironment(macCatalyst)
        let supportsCLI = true
        #else
        let supportsCLI = false
        #endif
        return [
            "type": "diagnostics", "schema_version": 1,
            "app_version": token("CFBundleShortVersionString") as Any? ?? NSNull(),
            "app_build": token("CFBundleVersion") as Any? ?? NSNull(),
            "source_revision": revision as Any? ?? NSNull(),
            "source_dirty": dirty as Any? ?? NSNull(),
            "compiled_topic_cli_protocol": Self.topicProtocol,
            "declared_topic_cli_protocol": declared as Any? ?? NSNull(),
            "topic_cli_protocol_compatible": declared == Self.topicProtocol && supportsCLI,
            "topic_cli_supported": supportsCLI,
            "agent_voice_bridge_supported": false,
            "background_only_bundle": info["LSUIElement"] as? Bool ?? false,
            "runtime_configuration": "not_inspected",
            "speech_model": NSNull(), "runtime_model": NSNull(),
        ]
    }

    var summary: String {
        let values = fields
        return values.keys.sorted().filter { $0 != "type" }
            .map { "\($0): \(values[$0] is NSNull ? "unknown" : String(describing: values[$0]!))" }.joined(separator: "\n")
    }
}

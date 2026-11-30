import Foundation
import Testing
@testable import Listen

/// Explicit diagnostic against owner-selected endpoints. Uses the app's credential
/// adapter without exporting credentials; no model or state-changing tool is used.
@MainActor @Suite struct NativeMCPReadOnlyProbe {
    @Test(.enabled(if: ProcessInfo.processInfo.environment["LISTEN_MCP_READONLY_PROBE"] == "1"), .timeLimit(.minutes(2)))
    func inspectSelectedConnection() async throws {
        try #require(AudioCapture.physicalInputDisabled && TalkBack.muted)
        let env = ProcessInfo.processInfo.environment
        let sourceHost = try #require(env["LISTEN_MCP_SOURCE_HOST"])
        let target = try #require(env["LISTEN_MCP_TARGET_URL"].flatMap(URL.init(string:)))
        let capability = try #require(env["LISTEN_MCP_READONLY_CAPABILITY"])
        let output = try #require(env["LISTEN_MCP_PROBE_OUTPUT"])
        let original = MCPStore()
        let binding = try #require(original.servers.first { $0.endpoint.host() == sourceHost })
        try #require(binding.permissions.contains { $0.id == capability })
        let selectedID = binding.id
        let inspection = MCPStore(makeClient: { server, credential in
            guard server.id == selectedID else { throw MCPFailure.unavailable }
            return try MCPClient(endpoint: target, revision: server.revision, token: credential)
        })
        let resolved = await inspection.resolve([capability])
        let tool = try #require(resolved.tools.first)
        let client = try #require(tool.client)
        let observed = await client.call(tool.descriptor, arguments: [:])
        var fields: [String: Any] = ["target_host": target.host() ?? "", "resolved": resolved.tools.count,
                                   "source_config_unchanged": true, "read_only_capability": capability]
        switch observed {
        case .completed(let outcome):
            let detail: String
            switch outcome { case .succeeded(let d), .failed(let d): detail = d }
            if let object = (try? JSONDecoder().decode(HarnessValue.self, from: Data(detail.utf8)))?.object {
                var summary: [String: HarnessValue] = [:]
                for key in ["outcome", "speech", "spoken", "power", "app"] { summary[key] = object[key] }
                if let player = object["player"]?.object {
                    summary["player"] = .object(player.filter { ["state", "connected", "title", "version"].contains($0.key) })
                }
                fields["status"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(HarnessValue.object(summary)))
            }
        default: fields["status"] = "No confirmed read-only observation"
        }
        try JSONSerialization.data(withJSONObject: fields, options: [.prettyPrinted, .sortedKeys])
            .write(to: URL(fileURLWithPath: output))
    }
}

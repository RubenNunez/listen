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
        let binding = try #require(original.servers.first { $0.endpoint.host() == sourceHost && $0.permissions.contains { $0.id == capability } })
        try #require(binding.permissions.contains { $0.id == capability })
        let selectedID = binding.id
        let inspection = MCPStore(makeClient: { server, credential in
            guard server.id == selectedID else { throw MCPFailure.unavailable }
            return try MCPClient(endpoint: target, revision: server.revision, token: credential)
        })
        let resolved = await inspection.resolve([capability])
        let tool = try #require(resolved.tools.first)
        // Metadata methods only. A selected capability can never cause tools/call.
        let fields: [String: Any] = ["target_host": target.host() ?? "", "resolved": resolved.tools.count,
            "source_config_unchanged": true, "selected_capability": capability,
            "discovered_tool": tool.descriptor.name, "guidance": tool.guidance ?? "", "tools_called": 0]
        try JSONSerialization.data(withJSONObject: fields, options: [.prettyPrinted, .sortedKeys])
            .write(to: URL(fileURLWithPath: output))
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: output)
    }
}

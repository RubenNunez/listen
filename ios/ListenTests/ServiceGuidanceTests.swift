import Foundation
import Testing
@testable import Listen

/// A server's MCP `instructions` reach the model as bounded data beside its own tools.
@Suite struct ServiceGuidanceTests {
    private actor Wire {
        var methods: [String] = []
        let discovery: HarnessValue?
        let initialize: HarnessValue
        init(discovery: HarnessValue?, initialize: HarnessValue = .null) { self.discovery = discovery; self.initialize = initialize }
        func send(_ request: URLRequest, id: String?) throws -> MCPHTTPResponse {
            let method = try JSONDecoder().decode(HarnessValue.self, from: request.httpBody!).object!["method"]!.string!
            methods.append(method)
            var result: [String: HarnessValue]
            switch method {
            case "server/discover":
                guard let discovery else { throw MCPFailure.remote }
                result = ["supportedVersions": .array([.string(MCPRevision.current.rawValue)]), "capabilities": .object([:]), "ttlMs": .integer(0)]
                result["instructions"] = discovery
            case "initialize":
                result = ["protocolVersion": .string(MCPRevision.legacy.rawValue), "capabilities": .object([:])]
                if initialize != .null { result["instructions"] = initialize }
            case "notifications/initialized": return .init(status: 202, headers: [:], data: Data())
            case "tools/list": result = ["tools": .array([])]
            default: throw MCPFailure.unsupported
            }
            let reply: HarnessValue = .object(["jsonrpc": .string("2.0"), "id": .string(id!), "result": .object(result)])
            return .init(status: 200, headers: [:], data: try JSONEncoder().encode(reply))
        }
    }

    private func client(_ wire: Wire, _ revision: MCPRevision) throws -> MCPClient {
        try MCPClient(endpoint: URL(string: "https://synthetic.invalid/mcp")!, revision: revision, exchange: { try await wire.send($0, id: $1) })
    }

    @Test func currentServersAreAskedOnceThroughDiscovery() async throws {
        let wire = Wire(discovery: .string("  Use the demo target names.\r\nNever guess.  "))
        let client = try client(wire, .current)
        #expect(await client.instructions() == "Use the demo target names.\nNever guess.")
        #expect(await client.instructions() == "Use the demo target names.\nNever guess.")
        #expect(await wire.methods == ["server/discover"])
    }

    @Test func legacyServersGiveTheirGuidanceAtInitialization() async throws {
        let wire = Wire(discovery: nil, initialize: .string("Legacy demo guidance."))
        let client = try client(wire, .legacy)
        _ = try await client.listTools()
        #expect(await client.instructions() == "Legacy demo guidance.")
        #expect(await !wire.methods.contains("server/discover"))
    }

    @Test func missingOrUnsafeGuidanceIsDroppedAndToolsStillLoad() async throws {
        let unsafe: [HarnessValue] = [.integer(3), .string(""), .string(" \n "), .string("Hidden\u{202E}text"), .string("Null\u{0}byte"),
                                      .string(String(repeating: "a", count: 4097)), .object(["text": .string("not a string")])]
        for value in unsafe {
            let client = try client(Wire(discovery: value), .current)
            #expect(await client.instructions() == nil)
        }
        let failing = Wire(discovery: nil)
        let client = try client(failing, .current)
        #expect(await client.instructions() == nil)
        #expect(try await client.listTools().isEmpty)
        // Exactly at the limit, tabs and line breaks are kept.
        let longest = String(repeating: "a", count: 4093) + "\n\tb"
        #expect(MCPClient.guidance(.string(longest)) == longest)
    }

    @Test func guidanceStaysWithTheToolsOfItsOwnServer() throws {
        let home = MCPServerBinding(name: "Demo home", endpoint: URL(string: "https://home.invalid/mcp")!)
        let media = MCPServerBinding(name: "Demo media", endpoint: URL(string: "https://media.invalid/mcp")!)
        let client = try client(Wire(discovery: nil), .current)
        let descriptor = MCPTool(name: "demo", description: "", inputSchema: ["type": .string("object")])
        func tool(_ id: String, _ binding: MCPServerBinding, _ guidance: String?) -> AssistantTool {
            .init(capability: .init(id), descriptor: descriptor, client: client, standing: false, binding: binding, guidance: guidance)
        }
        let tools = [tool("home.on", home, "Home rules."), tool("media.play", media, "Media rules."),
                     tool("home.off", home, "Home rules."), tool("plain.tool", media, nil)]
        #expect(VoiceAssistantSession.serviceGuidance(tools) == .array([
            .object(["tools": .array([.string("home.off"), .string("home.on")]), "instructions": .string("Home rules.")]),
            .object(["tools": .array([.string("media.play")]), "instructions": .string("Media rules.")]),
        ]))
        #expect(VoiceAssistantSession.serviceGuidance(tools, only: ["media.play"]) == .array([
            .object(["tools": .array([.string("media.play")]), "instructions": .string("Media rules.")]),
        ]))
        #expect(VoiceAssistantSession.serviceGuidance(tools, only: ["plain.tool"]) == .array([]))
    }
}

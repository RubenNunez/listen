import Foundation
import Testing
@testable import Listen

/// The owner, not Listen's code, decides which optional arguments a binding requires.
@Suite struct OwnerRequiredArgumentsTests {
    private static let schema: [String: HarnessValue] = [
        "type": .string("object"),
        "properties": .object([
            "kind": .object(["type": .string("array"), "title": .string("Kind"),
                             "items": .object(["type": .string("string"), "enum": .array([.string("lamp"), .string("fan")])])]),
            "area": .object(["type": .string("string"), "title": .string("Area")]),
            "level": .object(["type": .string("integer")]),
            "name": .object(["type": .string("string")]),
        ]),
        "required": .array([.string("name")]),
    ]
    private static let tool = MCPTool(name: "switch_demo", description: "Synthetic switch.", inputSchema: schema)

    private actor Wire {
        var calls = 0
        func send(_ request: URLRequest, id: String?) throws -> MCPHTTPResponse {
            let method = try JSONDecoder().decode(HarnessValue.self, from: request.httpBody!).object!["method"]!.string!
            let result: HarnessValue
            switch method {
            case "initialize": result = .object(["protocolVersion": .string(MCPRevision.legacy.rawValue), "capabilities": .object([:])])
            case "notifications/initialized": return .init(status: 202, headers: [:], data: Data())
            case "tools/list": result = .object(["tools": .array([.object(["name": .string(OwnerRequiredArgumentsTests.tool.name),
                "description": .string(OwnerRequiredArgumentsTests.tool.description), "inputSchema": .object(OwnerRequiredArgumentsTests.schema)])])])
            case "tools/call":
                calls += 1
                result = .object(["content": .array([.object(["type": .string("text"), "text": .string("Synthetic switch acknowledged.")])]), "isError": .bool(false)])
            default: throw MCPFailure.unsupported
            }
            return .init(status: 200, headers: [:], data: try JSONEncoder().encode(HarnessValue.object(["jsonrpc": .string("2.0"), "id": .string(id!), "result": result])))
        }
    }

    @Test func requiredArgumentsMustBeNonEmptyAndTheModelSeesThem() throws {
        let plain = Self.tool
        #expect(plain.accepts(["name": .string("Demo")]))
        let bound = plain.requiring(["kind", "area", "unknown"])
        try #require(bound.fields != nil)
        #expect(bound.required == ["name", "kind", "area"])
        // The server's order stays first, so the confirmation card keeps its order.
        #expect(bound.inputSchema["required"] == .array([.string("name"), .string("area"), .string("kind")]))
        let properties = try #require(bound.inputSchema["properties"]?.object)
        #expect(properties["kind"]?.object?["minItems"] == .integer(1))
        #expect(properties["area"]?.object?["minLength"] == .integer(1))
        #expect(properties["unknown"] == nil, "a name the schema does not declare adds nothing the server accepts")
        let full: [String: ConversationValue] = ["name": .string("Demo"), "kind": .array([.string("lamp")]), "area": .string("Demo A")]
        #expect(bound.accepts(full))
        for (key, empty) in [("kind", ConversationValue.array([])), ("area", .string("  "))] {
            var arguments = full
            arguments[key] = empty
            #expect(!bound.accepts(arguments), "empty \(key)")
            arguments[key] = nil
            #expect(!bound.accepts(arguments), "missing \(key)")
        }
        #expect(plain.requiring(["level"]).accepts(["name": .string("Demo"), "level": .integer(0)]))
        #expect(!plain.requiring(["level"]).accepts(["name": .string("Demo")]))
        #expect(plain.requiring([]) == plain && plain.requiring(["unknown"]) == plain)
    }

    @Test func olderBindingsKeepTheFormerGuardUntilTheOwnerChooses() throws {
        let legacy = try JSONDecoder().decode(MCPToolPermission.self,
            from: Data(#"{"id":"home.off","tool":"HassTurnOff","withoutConfirmation":true}"#.utf8))
        #expect(legacy.requiredArguments == nil && legacy.effectiveRequiredArguments == ["domain"])
        var chosen = legacy
        chosen.requiredArguments = []
        #expect(chosen.effectiveRequiredArguments.isEmpty, "the owner's explicit choice replaces the former guard")
        #expect(MCPToolPermission(id: "demo", tool: "switch_demo").effectiveRequiredArguments.isEmpty)
        let encoded = String(decoding: try JSONEncoder().encode(MCPToolPermission(id: "demo", tool: "switch_demo")), as: UTF8.self)
        #expect(!encoded.contains("requiredArguments"), "an unset choice leaves the saved file as older builds wrote it")
    }

    @MainActor @Test func aSessionGetsTheToolAsTheOwnerBoundIt() async throws {
        let wire = Wire()
        let file = URL.temporaryDirectory.appending(path: "owner-required-\(UUID())/mcp.json")
        func store() -> MCPStore {
            MCPStore(file: file, readSecret: { _ in nil }, writeSecret: { _, _ in }, deleteSecret: { _ in },
                     makeClient: { binding, _ in try MCPClient(endpoint: binding.endpoint, revision: .legacy, exchange: { try await wire.send($0, id: $1) }) })
        }
        try store().save(.init(name: "Synthetic switches", endpoint: URL(string: "https://synthetic.invalid/mcp")!, permissions: [
            .init(id: "demo.switch", tool: "switch_demo", requiredArguments: ["kind"])]))
        let reread = store()
        #expect(reread.servers.first?.permissions.first?.requiredArguments == ["kind"])
        let (tools, missing) = await reread.resolve(["demo.switch"])
        let bound = try #require(tools.first)
        #expect(missing.isEmpty && bound.descriptor.required == ["name", "kind"])
        #expect(bound.registered?.required == ["name", "kind"])
        let client = try #require(bound.client)
        let rejected = await client.call(bound.descriptor, arguments: ["name": .string("Demo"), "kind": .array([])])
        #expect(rejected == .completed(.failed(detail: "The tool arguments do not match its supported schema.")))
        #expect(await wire.calls == 0, "a call without the required detail is never sent")
        #expect(await client.call(bound.descriptor, arguments: ["name": .string("Demo"), "kind": .array([.string("lamp")])])
                == .completed(.succeeded(detail: "Synthetic switch acknowledged.")))
        for names in [["kind", "kind"], ["not a name"], Array(repeating: "x", count: 33).enumerated().map { "x\($0.offset)" }] {
            #expect(throws: MCPFailure.self) {
                try reread.save(.init(name: "Synthetic invalid", endpoint: URL(string: "https://synthetic.invalid/other")!, permissions: [
                    .init(id: "demo.invalid", tool: "switch_demo", requiredArguments: names)]))
            }
        }
    }

    @MainActor @Test func aRemovedOwnerRequiredFieldLeavesTheBindingUnavailable() async throws {
        let wire = Wire()
        let store = MCPStore(file: URL.temporaryDirectory.appending(path: "missing-required-\(UUID())/mcp.json"),
            readSecret: { _ in nil }, writeSecret: { _, _ in }, deleteSecret: { _ in },
            makeClient: { binding, _ in try MCPClient(endpoint: binding.endpoint, revision: .legacy,
                exchange: { try await wire.send($0, id: $1) }) })
        try store.save(.init(name: "Synthetic changed schema", endpoint: URL(string: "https://synthetic.invalid/mcp")!,
            permissions: [.init(id: "demo.changed", tool: "switch_demo", requiredArguments: ["removed_target"])]))
        let result = await store.resolve(["demo.changed"])
        #expect(result.tools.isEmpty && result.missing == ["demo.changed"])
        #expect(await wire.calls == 0)
    }

    @Test func theEditorOffersOnlyWhatTheServerLeavesOptional() {
        #expect(MCPRequiredArgumentChoice.optional(in: Self.tool) == [
            .init(key: "area", label: "Area"), .init(key: "kind", label: "Kind"), .init(key: "level", label: "level")])
    }
}

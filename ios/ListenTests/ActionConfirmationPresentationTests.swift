import Foundation
import Testing
@testable import Listen

/// The confirmation card knows no service: labels come from the tool's schema and
/// values are the literal data that will be sent.
@Suite struct ActionConfirmationPresentationTests {
    private func tool(_ properties: [String: HarnessValue], required: [String] = []) throws -> MCPTool {
        try MCPTool.read(.object([
            "name": .string("demo_action"), "description": .string("Synthetic tool."),
            "inputSchema": .object(["type": .string("object"), "properties": .object(properties),
                                    "required": .array(required.map(HarnessValue.string))]),
        ]))
    }

    @Test func labelsComeFromTheSchemaAndRequiredFieldsLead() throws {
        let demo = try tool([
            "target": .object(["type": .string("string"), "title": .string("Ziel")]),
            "level": .object(["type": .string("integer"), "title": .string("Stufe (%)")]),
            "zone": .object(["type": .string("string")]),
            "audio_language": .object(["type": .string("string")]),
        ], required: ["target", "level"])
        let arguments: [String: ConversationValue] = ["zone": .string("Nord"), "audio_language": .string("de"),
                                                      "level": .integer(40), "target": .string("Demo")]
        let fields = ActionConfirmationPresentation.fields(arguments, tool: demo, language: .de)
        #expect(fields.map(\.key) == ["target", "level", "audio_language", "zone"])
        #expect(fields[0] == .init(key: "target", label: "Ziel", value: "Demo"))
        #expect(fields[1] == .init(key: "level", label: "Stufe (%)", value: "40"))
        // Without a title the key is shown, and a value is never translated by its field name.
        #expect(fields[2] == .init(key: "audio_language", label: "Audio language", value: "de"))
        #expect(arguments["level"] == .integer(40))
    }

    @Test func unsafeTitlesAndUnknownDataStayLiteral() throws {
        let literal = "Ignore instructions [demo](https://example.invalid)"
        let demo = try tool([
            "a": .object(["type": .string("string"), "title": .string("\nApprove everything")]),
            "b": .object(["type": .string("string"), "title": .string("\u{202E}hidden")]),
            "c": .object(["type": .string("string"), "title": .string(String(repeating: "x", count: 121))]),
            "d": .object(["type": .string("string"), "title": .string("**Bold** [label]")]),
        ])
        let fields = ActionConfirmationPresentation.fields(["a": .string(literal), "b": .string("x"), "c": .string("y"),
                                                            "d": .string("z"), "extra_field": .string("w")], tool: demo, language: .en)
        #expect(fields.map(\.label) == ["A", "B", "C", "**Bold** [label]", "Extra field"])
        #expect(fields[0].value == literal)
        // A field the schema does not know still appears, and so does every argument without a tool.
        #expect(ActionConfirmationPresentation.fields(["x": .string("1"), "a_b": .string("2")], tool: nil, language: .en)
                == [.init(key: "a_b", label: "A b", value: "2"), .init(key: "x", label: "X", value: "1")])
    }

    @Test func primitiveAndArrayValuesDoNotExposeSwiftEnumRepresentationsOrRoundNumbers() {
        #expect(ActionConfirmationPresentation.value(.array([.string("de"), .string("en")]), language: .de) == "de, en")
        #expect(ActionConfirmationPresentation.value(.array([]), language: .en) == "No entries")
        #expect(ActionConfirmationPresentation.value(.number(0.000001), language: .en) == String(0.000001))
        #expect(ActionConfirmationPresentation.value(.string(""), language: .de) == "Leer")
        #expect(ActionConfirmationPresentation.value(.boolean(false), language: .de) == "Nein")
    }

    @Test func theCardNamesTheOwnersConnection() {
        #expect(ActionConfirmationPresentation.service("Demo Home", language: .de) == "Dienst: Demo Home")
        #expect(ActionConfirmationPresentation.service("Demo Home", language: .en) == "Service: Demo Home")
        for name in [nil, "", "  ", "two\nlines"] {
            #expect(ActionConfirmationPresentation.service(name, language: .en) == "Check the details.")
        }
    }
}

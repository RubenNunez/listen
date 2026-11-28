import Foundation
import Testing

@Suite struct PortableConfigurationBoundary {
    @Test func voiceSettingsRequireTheRealNativeDecoderRatherThanAPortableSubstitute() throws {
        var value = try #require(JSONSerialization.jsonObject(with: Data(SystemConfig().json.utf8)) as? [String: Any])
        value["conversation"] = NSNull()
        let withoutVoice = try JSONSerialization.data(withJSONObject: value)
        #expect(try JSONDecoder().decode(SystemConfig.self, from: withoutVoice).conversation == nil)
        value["conversation"] = ["enabled": false]
        let bytes = try JSONSerialization.data(withJSONObject: value)
        #expect(throws: NativeVoiceConfigurationRequired.self) { try JSONDecoder().decode(SystemConfig.self, from: bytes) }
        #expect(throws: NativeVoiceConfigurationRequired.self) { try JSONEncoder().encode(VoiceAssistantConfiguration()) }
        #expect(throws: NativeVoiceConfigurationRequired.self) { try VoiceAssistantConfiguration().validate() }
    }

    @Test func portableSourcesStayLinkedToTheActualAppFiles() throws {
        let package = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let names = ["HarnessConfiguration", "HarnessConfigurationStore", "HarnessJSONKeys", "HarnessMigration", "HarnessValidation"]
        let files = names.map { "Sources/HarnessCore/\($0).swift" }
            + ["Tests/HarnessCoreTests/SystemConfig.swift", "Tests/HarnessCoreTests/HarnessConfigurationTests.swift"]
        for file in files {
            let link = package.appending(path: file)
            let target = try FileManager.default.destinationOfSymbolicLink(atPath: link.path)
            #expect(!target.hasPrefix("/"), "source links must work in a fresh checkout")
            #expect(FileManager.default.isReadableFile(atPath: link.resolvingSymlinksInPath().path))
        }
    }
}

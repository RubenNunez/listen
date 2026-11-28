import Foundation
import Testing
@testable import Listen

@Suite struct ArtifactDiagnostics {
    @Test func missingProvenanceIsUnknownRatherThanTheRunningRepository() {
        let report = CLIDiagnostics(info: [:]).fields
        #expect(report["source_revision"] is NSNull)
        #expect(report["source_dirty"] is NSNull)
        #expect(report["app_build"] is NSNull)
        #expect(report["agent_voice_bridge_supported"] as? Bool == false)
        #expect(report["runtime_configuration"] as? String == "not_inspected")
        #expect(report["speech_model"] is NSNull && report["runtime_model"] is NSNull)
    }

    @Test func provenanceAndProtocolMismatchStayVisible() throws {
        let revision = String(repeating: "a1", count: 20)
        let report = CLIDiagnostics(info: ["CFBundleVersion": "60", "CFBundleShortVersionString": "1.0",
            "ListenSourceRevision": revision, "ListenSourceDirty": "true", "ListenCommandLineVersion": 3,
            "LSUIElement": true]).fields
        #expect(report["source_revision"] as? String == revision)
        #expect(report["source_dirty"] as? Bool == true)
        #expect(report["app_build"] as? String == "60")
        #expect(report["declared_topic_cli_protocol"] as? Int == 3)
        #expect(report["compiled_topic_cli_protocol"] as? Int == 1)
        #expect(report["topic_cli_protocol_compatible"] as? Bool == false)
        #expect(report["background_only_bundle"] as? Bool == true)
        #expect(try JSONSerialization.data(withJSONObject: report).count < 2000)
    }

    @Test func metadataCannotInjectTerminalTextOrPretendAnUnbuiltCommitIsKnown() {
        for revision in ["unknown", "$(LISTEN_SOURCE_REVISION)", "abc123", String(repeating: "z", count: 40)] {
            #expect(CLIDiagnostics(info: ["ListenSourceRevision": revision]).fields["source_revision"] is NSNull)
        }
        let report = CLIDiagnostics(info: ["CFBundleVersion": "60\n\u{1b}[31m", "ListenSourceDirty": "unknown"])
        #expect(report.fields["app_build"] is NSNull)
        #expect(!report.summary.contains("\u{1b}"))
        #expect(report.fields["source_dirty"] is NSNull)
        #expect(CLIDiagnostics(info: ["ListenSourceDirty": "false"]).fields["source_dirty"] as? Bool == false)
    }

    @Test func diagnosticsCannotRequestAudioOrSelectOwnerSettings() throws {
        let command = try CLIArguments.parse(["-cli", "diagnostics", "--json"])
        #expect(command.command == .diagnostics && command.json)
        for option in [["--demo"], ["--topic", "Private topic"], ["--duration", "1"]] {
            #expect(throws: CLIError.self) { try CLIArguments.parse(["diagnostics"] + option) }
        }
    }
}

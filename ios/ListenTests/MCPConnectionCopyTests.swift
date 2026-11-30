import Foundation
import Testing
@testable import Listen

@Suite struct MCPConnectionCopyTests {
    @Test func systemLocaleAndExplicitAppPreferenceAreIndependentOfTopicLanguage() {
        for identifier in ["de", "de_CH", "de_DE"] {
            #expect(MCPConnectionCopy(locale: Locale(identifier: identifier)).german)
        }
        for identifier in ["en", "en_CH", "fr_CH"] {
            #expect(!MCPConnectionCopy(locale: Locale(identifier: identifier)).german)
        }
        // The owner can choose German on an English device without changing its OS.
        let german = MCPConnectionCopy(locale: Locale(identifier: "en_CH"), preference: .de)
        #expect(german.text(.withoutConfirmation) == "Ohne Rückfrage erlauben")
        #expect(german.text(.removePermission) == "Freigabe entfernen")
        let english = MCPConnectionCopy(locale: Locale(identifier: "de_CH"), preference: .en)
        #expect(english.text(.save) == "Save")
        #expect(MCPConnectionCopy.Preference(rawValue: "unexpected") == nil)
    }

    @Test func countsDescribeSelectedPermissionsWithoutImplyingExecutedCalls() {
        let german = MCPConnectionCopy(locale: Locale(identifier: "de_CH"))
        #expect(german.toolCount(0) == "0 Werkzeuge freigegeben")
        #expect(german.toolCount(1) == "1 Werkzeug freigegeben")
        #expect(german.toolCount(20) == "20 Werkzeuge freigegeben")
        let english = MCPConnectionCopy(locale: Locale(identifier: "en"))
        #expect(english.toolCount(1) == "1 tool enabled")
        #expect(english.toolCount(20) == "20 tools enabled")
    }

    @Test func technicalNamesArePreservedInTheRequiredArgumentExplanation() {
        let names = ["synthetic_target_id", "synthetic.scope"]
        for preference in [MCPConnectionCopy.Preference.de, .en] {
            let copy = MCPConnectionCopy(locale: Locale(identifier: "en"), preference: preference)
            let text = copy.requiredArguments(names)
            #expect(names.allSatisfy { text.contains($0) })
            #expect(copy.text(.confirmationHelp).contains(preference == .de ? "alle seine Ziele" : "any of its targets"))
        }
    }
}

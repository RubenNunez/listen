import Foundation
import Testing
@testable import Listen

@Suite struct VoiceToolCapacityTests {
    @Test func multipleServicesCanRequestMoreThanSixteenExplicitBindings() throws {
        for count in [17, 20, 32] {
            let ids = (0..<count).map { "synthetic.capability.\($0)" }
            let config = VoiceAssistantConfiguration(enabled: true, toolIDs: ids)
            try config.validate()
            let restored = try JSONDecoder().decode(VoiceAssistantConfiguration.self,
                from: JSONEncoder().encode(config))
            try restored.validate()
            #expect(restored.toolIDs == ids)
        }
    }

    @Test func theLargerCapacityStillRejectsOverflowDuplicatesAndInvalidIDs() {
        let ids = (0..<32).map { "synthetic.capability.\($0)" }
        for invalid in [ids + ["synthetic.overflow"], Array(ids.prefix(31)) + [ids[0]], ["synthetic/invalid"]] {
            let config = VoiceAssistantConfiguration(enabled: true, toolIDs: invalid)
            #expect(throws: MCPFailure.self) { try config.validate() }
        }
    }
}

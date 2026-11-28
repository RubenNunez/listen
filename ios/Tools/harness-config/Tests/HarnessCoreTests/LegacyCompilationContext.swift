// SystemConfig's actual source is linked beside this file. Its decoder and
// defaults are tested unchanged. These names satisfy compile-time dependencies;
// they do not run or simulate an answer engine or a speech configuration.
import Foundation

enum Language { case de, en }
enum AnswerEngine {
    static let nothing = "NO_ANSWER"
    static let update = "UPDATE"
}

enum NativeVoiceConfigurationRequired: Error { case unavailableInPortableChecks }

/// The native voice configuration depends on the app's model/voice catalogue.
/// This test-only boundary deliberately refuses every voice-bearing legacy value,
/// rather than pretending to decode or validate it with replacement defaults.
/// The actual voice decoder/validator is covered by the native ListenTests target.
struct VoiceAssistantConfiguration: Codable, Equatable {
    init() {}
    init(from decoder: any Decoder) throws { throw NativeVoiceConfigurationRequired.unavailableInPortableChecks }
    func encode(to encoder: any Encoder) throws { throw NativeVoiceConfigurationRequired.unavailableInPortableChecks }
    func validate() throws { throw NativeVoiceConfigurationRequired.unavailableInPortableChecks }
}

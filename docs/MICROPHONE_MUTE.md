# Microphone mute and unfinished requests

Mute closes the capture/ingestion gate immediately. Existing answers, playback and tool receipts keep running. Fully finalized pending turns use the ordinary turn and permission path once. Muting is never an action grant.

For the voice assistant's whole-utterance recognizer, an unfinished turn may wait for one bounded seal of audio already captured. The analyzer is asked to finalize through the last sample actually yielded in its converted format, excluding the exclusive end timestamp. A 1.2-second independent deadline bounds analyzer work and result-stream drainage. This is a finalization allowance, not a measured response-time guarantee.

Only provider-final revisions of every known pending segment can complete the turn. Revisions must cover the original positive audio ranges and stay inside the frozen captured window. Missing parts, unknown extra segments, borrowed committed prefixes, duplicates, old revisions and provisional callbacks do not submit anything. No wording heuristic converts a partial sentence into a final request. The ordinary muted transcript stream stays closed.

An incomplete or failed seal leaves the complete draft, including any unfinished constraint, in `VoiceAssistantSession.unsubmittedInput`. The UI must identify it as not sent, rather than implying that work is running. The owner can dismiss it or speak again after unmuting. Unmute, pause, interruption, stop and a newer committed request invalidate the old seal. Fresh recognition never waits for its completion.

Other transports and sentence-refinement/card pipelines keep their conservative mute behavior; they do not claim to support sealed recognition.

## Evidence and limits

`MicrophoneInputSealTests` checks the pure completion boundary. The synthetic `VoiceAssistantSessions` mute cases exercise the actual session and mocked model/gateway, including a long draft, constraint preservation, stale seals and repeated toggles. `LiveRecognitionMuteProbe.capturedAudioFinalizesWithoutAcceptingMutedFramesAndResumesAcrossSeals` is an explicit opt-in, installed-assets-only file-fed probe. It creates no microphone, player, assistant or tool executor. Its WAV input and results remain outside Git. Native/file-fed checks must be run before claiming device recovery or acoustic performance; syntax checks and pure tests do not establish those facts.

Apple's [`SpeechAnalyzer.finalize(through:)`](https://developer.apple.com/documentation/speech/speechanalyzer/finalize(through:)) documentation, verified 30 November 2026, specifies inclusive timestamps and notes that published results may still be waiting in the application's result stream. `nil` only covers already consumed audio. The bounded seal therefore uses the converted feed clock and separately collects final results; late results after invalidation are discarded.

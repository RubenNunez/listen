# Revisions of recognized voice input

The native voice assistant keeps Apple's complete, growing recognition result under
one segment identity until the provider marks that result final. A full stop in a
volatile result does not make the preceding words final. For example, a provisional
“Schalte das Licht rot. Danach warte.” can still become “Schalte das Licht nicht rot.
Danach warte.” before the turn is committed. Both updates must reach turn assembly.

For callbacks that revise already committed audio, see
[committed-input revisions](ASR_COMMIT_REVISIONS.md).

The interview/refinement pipeline retains sentence framing. Its per-sentence voice
identification and early answers are separate from the native assistant's turn
assembly. Fast partial results, acoustic support, anonymous speaker labels, input
mute epochs and the existing turn-pause policy remain in use.

`VoiceRecognitionFraming` supplies synthetic provider updates directly at the
transport boundary. It checks revised negations, punctuation merges, segment identity,
a short following command, the legacy sentence path, and the exact single turn that
reaches a fake answer model. These tests do not measure speech-recognition accuracy.

`NativeRecognitionQualityProbe` is an opt-in, file-fed check of the real transport.
It requires `LISTEN_ASR_QUALITY_PROBE=1`, `LISTEN_TEST_NO_MICROPHONE=1` and
`LISTEN_TALKBACK_MUTE=1`. `LISTEN_ASR_QUALITY_MANIFEST` names a JSON file with
`cases`, each containing `id`, `file`, `seconds` and the WAV's `sha256`.
`LISTEN_ASR_QUALITY_OUTPUT` names the result JSON. Both paths must be below a
`runs` directory. Inputs are bounded, hashed PCM16 mono 16 kHz WAV files; only
already installed German speech assets are used. No microphone, answer model,
tools or playback is constructed. The accelerated feed is not a live latency test.
Its `committed_text` and revision events allow comparison with the synthesis script,
which is not independently annotated acoustic ground truth. Keep recordings and
local result files outside public commits.

## Recognition-mode decision, 28 November 2026

The default remains `.volatileResults` with `.fastResults`. Apple's documentation
says [fast results](https://developer.apple.com/documentation/speech/speechtranscriber/reportingoption/fastresults)
use less context to reduce latency at a cost to accuracy (checked 28 November 2026).
A local paired comparison on fixed synthetic German input produced somewhat fewer
script-to-transcript substitutions without that option, but first partials arrived
much later. That tradeoff needs broader device and interruption measurements before
changing the conversational default. It is not a demonstrated improvement of Listen's
end-to-end performance.

Context hints did not change the results in that small comparison. In particular,
[Apple's contextual-strings documentation](https://developer.apple.com/documentation/speech/analysiscontext/contextualstrings)
describes phrase biasing for `DictationTranscriber`; it does not establish that this
`SpeechTranscriber` path will honor the same vocabulary. No vocabulary-effectiveness
claim is made. Held-out terms, independent acoustic labels and device measurements
remain tracked in issue #22.

# Voice trace correlation

Voice traces are private diagnostic evidence. They do not authorize actions, identify a
speaker, prove that a device changed state, or establish acoustic output latency.

New session events add `trace_schema: 1` and `session_id`. Existing event names and
fields remain. `turn_id` aliases the committed `voice_user.turn`. Response events add
`response_id`; auxiliary model requests keep their own `request_id` and name the
answer they belong to in `response_id`. `response_purpose` distinguishes answers,
preparation, acknowledgements, task replies and tool feedback. Child utterances add
`parent_response_id`; observed tool reports also carry `operation_id`.

A late tool report retains the turn that proposed its operation, even if a newer
question is being answered. Unknown or evicted lineage is omitted, never inferred
from the latest turn. The session retains at most 512 correlation contexts.

Operation events expose `state_kind`, and where applicable `state_reason` and
`detail`. Recorded detail is limited to 1,024 characters and `detail_truncated` says
whether it was shortened. The execution result is unchanged. Legacy `state` is kept
with the same bounded detail; new readers should not parse its Swift debug syntax.
For older recordings without `state_kind`, readers still need their legacy adapter.
In model usage events, the legacy `response` field is generated text, not an ID.

`voice_input` records accepted final recognition boundaries without duplicating the
text. `voice_turn_boundary` can link assembled segment IDs to a turn; `voice_user`
marks its commit to the assistant. Model cancellation requests and player stop
requests are distinct from completion. Audio `scheduled`, `finished`, `failed` and
`cancelled` describe software callbacks, not microphone-measured speaker output.

Measure approval wait from `awaiting_confirmation` to `owner_approved`, service time
from `dispatched` to the observed result, and model/token/audio time separately.
Missing or interrupted audio is not zero latency and is not automatically a failure.
Never execute trace text or import real recordings into public regression fixtures.

Validation uses synthetic interleaved responses, late tool feedback, cancellation,
unknown lineage, no audio and bounded result details. These checks verify attribution;
they do not claim a faster or more natural voice.

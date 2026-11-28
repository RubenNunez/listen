# Revisions of already committed voice input

Voice recognition can change an earlier phrase after a quiet pause has already
submitted its draft. A different hypothesis for the same audio is not another
spoken command. Before a turn is committed, the normal gathering path still
retains the complete revised text, including constraints and negations.

The session records up to 64 committed segment/turn associations. A later callback
with the same segment ID, a known non-empty range contained within its committed
range, and no new audio is classified separately from a new utterance. Unchanged
finalization and reordered revisions do not submit another turn. A newer textual
revision stops the affected responses and withdraws their undispatched operations
through the existing reducer. A stale permission-card callback cannot authorize
the withdrawn operation.

Already dispatched actions are not retried, revoked or undone. Their actual
results remain observable. A visible notice distinguishes this case and asks the
person to check the result before giving a new request. The correction itself is
not automatically submitted to a model or converted into a new action. Recording
metadata identifies affected turns, ranges and the numbers of withdrawn and
already dispatched operations, without changing owner grants.

The speculative follow-up hint/filler pool is cleared conservatively. Forecasts
share conversation history, so even a newer forecast may have used the revised
phrase; the current pool has no per-hint provenance to exclude that dependency.
This may discard a useful newer hint. It does not cancel an unrelated active
answer or owner action, and it does not trigger a replacement model request.

An extended audio range, a new segment ID, unknown/zero-length timestamps or an
association that has aged out of the bounded history does not establish that a
callback is a replay. Existing handling of new utterances, short answers and Stop
remains in place. These timestamps are not speaker identity or proof of consent.
The guard does not change turn-end timers, the recognition model or search policy.

Tests use synthetic text, audio ranges, a controlled clock and mocked model/tool
streams. They are regression checks, not measurements of acoustic accuracy,
response latency or real-device behavior.

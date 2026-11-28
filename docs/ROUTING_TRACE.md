# Routing fallback observations

A completed classifier request does not guarantee an accepted routing decision.
The reasoning-tier selection still requires confidence and selected probability
of at least 0.7, a valid choice/distribution and unique JSON keys. A rejected tier
continues to use the existing main-model fallback. This threshold, request count,
tool/web handling, grants and turn timers are unchanged.

`voice_route` records a bounded typed `state_reason` in addition to its existing
response association and fallback model:

- `state=fallback`, `state_reason=low_confidence`: the completed response contains
  a structurally valid tier choice that fails the existing confidence boundary.
- `state=fallback`, `state_reason=invalid_response` or `response_too_large`: the
  completed decision did not pass the native parser.
- `state=unavailable`, `state_reason=request_failed`: the routing request did not
  yield a decision to the parser. This alone does not identify a provider outage;
  limits, timeouts and request failures must be investigated separately.
- `state=unavailable`, `state_reason=reviewer_not_configured`: no reviewer was set.
- `state=cancelled`, `state_reason=cancelled`: cancellation took precedence.
- Existing `state=model_unavailable` also identifies a selected model absent from
  configuration as `state_reason=selected_model_not_configured`.

Older recordings without these fields cannot distinguish policy fallback from
request failure by the `unavailable` label alone. Do not count that label as a
network-outage metric. Existing request/usage events supply separate completion
evidence. The new metadata does not log raw classifier responses or transcripts.

Synthetic parser checks retain the exact acceptance boundary and reject malformed
choices/distributions. Session regressions use mocked completed routing responses
and check the unchanged answer model, request counts and absence of tool dispatch.
These are observability checks, not an accuracy or response-time improvement.

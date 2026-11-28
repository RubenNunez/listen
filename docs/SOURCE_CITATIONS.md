# Citation reuse in voice follow-ups

Previously provider-reported source addresses can accompany a follow-up when its
validated spoken text cites the same page. This also applies to structured replies
with tools bound, replies where the planner withholds tools, and an earlier answer
whose playback was interrupted. An interruption does not establish what was heard.

Citation matching uses the decoded speech field, not serialized JSON or tool
arguments. Exact known link tokens qualify; unknown pages, URL prefixes, changed
queries and Markdown code examples do not. Provider address normalization is
unchanged: HTTP(S), no credentials, and removal of `utm_source=openai` only.
Inputs and citation counts remain bounded. Link detection performs no network I/O.

These addresses are provenance metadata. They do not contain a cached page, verify
a claim, establish freshness or authorize an action. Reusing a citation does not
increment the count of web searches. This change leaves search policy, model
routing, permissions and speech scheduling unchanged.

Validation uses synthetic provider events and mocked tool catalogues, including
interrupted playback and escaped JSON URLs. It establishes citation handling, not
a reduction in model latency or a general accuracy improvement. The broader
follow-up research performance work remains tracked in issue #23.

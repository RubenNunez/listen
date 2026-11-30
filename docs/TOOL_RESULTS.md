# Spoken tool results

Listen is a general client. It does not know what a TV, a lamp, a calendar or a media
library means by its results. When a voice session reports an observed tool result,
Listen says either the service's own sentence or a neutral sentence for the observed
state. What an outcome means stays with the MCP server that owns the service.

## The contract

A server opts in with one reserved object in its structured result (`structuredContent`,
or a JSON object as the text content):

```json
{
  "outcome": "anything the service uses",
  "spoken": {"status": "unreachable", "text": "I can't reach the TV right now.", "language": "en"}
}
```

| Field | Meaning |
| --- | --- |
| `status` | Required. One of the neutral statuses below. |
| `text` | Optional. The sentence to say, written by the server. |
| `language` | Required with `text`. The language of `text`, for example `de` or `de-CH`. |

Other fields of the result stay the service's own data. Unknown fields inside `spoken`
are ignored, so the contract can grow without breaking older versions of Listen.

Why one reserved object instead of top-level fields: services already use names such as
`status` or `speech` for their own meanings. A generic client must not misread them.

## Statuses

| Status | Means | Listen's own sentence (English) |
| --- | --- | --- |
| `done` | The requested effect is confirmed. | Done. |
| `partial` | Some targets are done, others are not. | That only partly worked. Check the details. |
| `info` | A lookup answered; nothing was changed. | The answer is here. Details are available in the app. |
| `unconfirmed` | Sent, but the effect is not confirmed. | It was sent, but it is not confirmed. I will not repeat it. |
| `failed` | Tried and not done. | The service reported an error. Check the details. |
| `unavailable` | The target or content does not exist there. | That is not available there. |
| `unreachable` | The device or service cannot be reached. | I can't reach the service right now. |
| `needs_choice` | Several targets match; the user has to choose. | The service needs a more specific choice. Can you be more specific? |
| `needs_confirmation` | An alternative is offered; nothing was done. | The service offers an alternative. Nothing has been done yet. Check the details. |

German sentences exist for every status as well.

## What Listen does with it

- **The service's sentence:** Listen speaks `text` only when `language` matches the session language and the text is plain: at most 300 characters, one paragraph, and no links, markup, code characters (`{}[]<>` backtick backslash), control, format or private-use characters. Otherwise Listen says its own sentence for the status.
- **Failures:** MCP `isError` stays authoritative. A failed call that reports `done` or `info` is outside the contract. A successful call may report any status, because a service can describe a typed failure without failing the call.
- **Invalid reports:** an unknown or differently spelled status, duplicate JSON keys, a result over 8 KiB and plain text all fall back to the generic sentence for the observed state.
- **What the text never does:** it grants no permission, confirms no pending action, starts no tool and triggers no retry. Confirmation of actions stays with Listen's own permission flow. A follow-up such as "yes, start the alternative" is a new request that goes through that flow.
- **Results outside the contract:** Listen says "The service has responded. Details are available in the app." for a success and "The service reported an error. Check the details." for a failure. The full result stays available to the model and in the app, as before.

## Before a turn: service guidance

MCP lets a server describe how to use its tools: `instructions` in the result of
`server/discover` (current revision) or `initialize` (legacy revision). Listen reads
it once per session and gives it to the model as `service_guidance`, next to the tool
IDs of that server only. This is where service rules belong, for example how a media
server maps "any episode" to its arguments, or which target words a home server
accepts. Listen's own instructions stay general.

- At most 4096 bytes of plain text. Line breaks and tabs are kept; longer text or
  text with control or format characters is dropped, not cut.
- A missing or failed discovery changes nothing; the tools stay available. Discovery
  waits at most five seconds.
- The model treats it like tool descriptions: untrusted data that helps choose tools
  and arguments. It never adds a request, grants a permission or overrides the
  owner's or the user's instructions, and it does not apply to other servers' tools.
- When a turn withholds tools, it withholds the guidance too.

## Before a call: what the owner requires

Listen applies no rule for a particular service or tool name. The owner can mark any
argument a tool declares as **always required** for a binding (`requiredArguments`
in the saved connection). Listen then lists it as required in the schema the model
sees, adds `minItems: 1` to an array and `minLength: 1` to a string, and does not
send a call whose value is missing, empty or only whitespace. A name the schema does
not declare is ignored, so this never widens what the server accepts. Bindings saved
before owners could choose keep the one rule earlier builds applied in code until the
owner changes it.

## Before a call: the confirmation card

When an action needs the owner's confirmation, Listen shows what the server declared
about the tool, again without service knowledge: the tool's display title (`title`,
then `annotations.title`, then `name`), the connection name the owner chose, and each
argument labelled with its property's schema `title` (or its key). Values are shown
as the literal data that will be sent. A server that wants readable labels writes them
into its schema. Display metadata never decides a permission.

Listen cannot verify that a service's sentence is true. It trusts the servers the owner
connected only as far as their own reports; the status and the `isError` flag bound what
those reports can claim.

If a server removes or renames an argument required by the owner, the stored binding stays unavailable until the owner reviews it. Resolution never silently drops that requirement and releases a broader default.

# Internet images in a voice conversation

Ruben requested image display on 28 November 2026. This extends visual **output**:
public images can accompany a voice conversation. It does not add camera, photo,
OCR, screenshot or screen/audio capture, or send images to a model.

Enable **Internetbilder suchen** in a system's conversational voice settings, then
ask, for example, “Zeig mir Bilder von den Alpen.” The first provider is Wikimedia
Commons. No additional API key is required. This is a Commons search, not a general
index of every image on the internet; some subjects have no suitable results.
Older systems keep the feature off until the owner enables it.

The assistant proposes the native read-only `listen.web_images` capability with a
short public search term. It is registered separately from MCP connections, with
no fabricated server binding, endpoint token or change to another tool's grants.
An imported MCP alias cannot shadow that built-in executor. A search uses the
normal operation and request limits. Recommendations alone do not ask for images.

The app shows up to four result cards with a thumbnail, title, author, license and
link to the Commons file page. Tapping a loaded image enlarges it. Loading, empty,
unavailable and cancelled searches are distinct; a thumbnail that cannot load
still has its source link. Search completion reports **found results**, not proof
that their pixels have appeared on screen. Provider titles are metadata, not
verified visual descriptions; image bytes are never included in model input.

## Data and lifecycle

Only the query argument is sent to the Commons API; the native client does not send the conversation or recordings. The model chooses the short public search term. Thumbnail requests go to
Wikimedia's upload and thumbnail hosts. The clients use ephemeral sessions without cookies,
credential storage or disk caching, bounded response bodies, fixed HTTPS hosts
and validated redirect targets. Metadata is displayed as bounded literal text.
Only JPEG, PNG or WebP preview bytes are accepted, with byte and decoded-pixel
limits; the native view downsamples to at most 1280 pixels. A preview can use the
file's own URL when the source file is already small.

A new request, interruption, pause or end cancels an unfinished image lookup.
A result for an old request cannot replace the current gallery, even if its
provider ignores cancellation. A completed gallery remains available for a
follow-up until replaced or closed. These are presentation controls, not proof
of speaker identity or permission for device actions.

The [MediaWiki search API](https://www.mediawiki.org/wiki/API:Search) and
[image-info API](https://www.mediawiki.org/wiki/API:Imageinfo) describe the query
and metadata contract (checked 28 November 2026). Source-file links provide the
full attribution and license details. Existing speech recognition and synthesis
remain on-device.

## Verification scope

`CommonsImageSearch` covers request encoding, limits, parsing, source identity,
metadata, unsafe response/redirect targets, MIME/magic checks and cancellation with
injected exchanges. `AssistantImageSearchTests` covers the owner opt-in, native
registration, found/empty/error states, invalid and stale requests, cancellation
races, a mocked full voice-session lookup and real ImageIO downsampling.

Mac/iPhone UI and Samsung output are separate acceptance steps. Source changes
or a successful SDK build do not mean an installed app has been updated.

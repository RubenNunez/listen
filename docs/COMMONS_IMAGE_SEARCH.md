# Wikimedia Commons image transport

`WebImageSearch` performs read-only searches of Wikimedia Commons file pages. It
is not a general Internet image index. The only input is a trimmed search query of
1–200 characters and at most 1024 UTF-8 bytes, without control characters. No account, token or subscription is
required by this adapter.

At most eight file-page candidates are requested and four raster thumbnails are
returned, in provider search order. Each result includes a Commons file-page
link, a title, and the author/license metadata reported by Commons. Missing
attribution fields remain empty; metadata does not independently verify ownership
or reuse rights. Consult the linked file page for the full attribution and terms.
Formatted metadata is reduced to literal text bounded by both character and UTF-8
byte counts (without splitting graphemes), never executed as HTML or
treated as model instructions.

The Foundation transport uses ephemeral sessions without cookies, credential
storage or caches. HTTPS API requests and redirects stay on the exact Commons API
endpoint; thumbnails stay on the exact `thumb.wikimedia.org` or
`upload.wikimedia.org` hosts under `/wikipedia/commons/`. Imageinfo's three known
`utm_source`, `utm_campaign` and `utm_content` parameters are removed before
retrieval; other thumbnail query parameters are rejected. Only
provider-returned bounded raster previews are loaded; for small files this can be
the original raster URL. SVG documents and arbitrary URLs are not downloaded.
Reported preview dimensions must be at most 1600 pixels per side, since Commons
may return a pregenerated size larger than the requested 640 pixels.
API bodies are bounded to
512 KiB while streaming; thumbnails to 2 MiB, with JPEG/PNG/WebP MIME and signature
checks. HTTP authentication challenges are cancelled; ordinary HTTPS trust
validation remains enabled. Cancellation propagates without automatic retries.

`thumbnailData(for:)` returns bytes, not a decoded image. The native gallery must
also bound decoded pixel dimensions and downsample. Search-result counts do not
establish that any image has downloaded or rendered. Images are for display;
this adapter supplies no camera, screen capture or model-vision input.

Synthetic, injected-exchange tests cover request construction, result ranking and
limits, missing/error responses, untrusted URLs, metadata cleanup, raster checks,
body bounds and cancellation. They do not establish live service availability or
native gallery layout.

Primary API references, checked 28 November 2026:

- [MediaWiki search and generator parameters](https://www.mediawiki.org/wiki/API:Search)
- [Image info, thumbnail bounds and formatted metadata](https://www.mediawiki.org/wiki/API:Imageinfo)
- [Commons API examples](https://commons.wikimedia.org/wiki/Commons:API/MediaWiki)

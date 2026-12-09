# Instagram Login rework & format options — design spec

**Status:** Approved in brainstorm 2026-12-06 (sections 1–4); pending owner review.
**Scope:** Replace the dead Basic Display request format in `InstagramPublisher` with the current
Instagram API with Instagram Login, add user-configured S3-compatible media hosting (Instagram
fetches media from public URLs), and ship the format options (Reel/Story/Feed) that publish-format
controls spec increment 3 depends on.

## Context

- `InstagramPublisher` targets the **Basic Display API request format** (`app_id` + base64 media in
  the query string) against `graph.instagram.com`. Basic Display was **discontinued 2024-12-04**;
  the current path is **Instagram API with Instagram Login**. The publisher cannot work as written.
- Instagram Login token model: short-lived tokens expire in ~1 hour; `/access_token` exchanges them
  for **60-day long-lived tokens**; `/refresh_access_token` refreshes long-lived tokens (must be ≥ 24 h
  old). Native authorization would use `ASWebAuthenticationSession` — deliberately **not** built here.
- Instagram content publishing **fetches media from a publicly accessible URL** (`image_url` /
  `video_url` on container creation); there is no binary/multipart upload. The app holds media
  locally as `Data` and has no hosting story — the blocker this spec solves.
- The publish-format-controls spec (`2026-12-06-publish-format-controls-design.md`) increment 3
  (Instagram format options) is blocked on this rework; the two ship together here because a format
  picker without a working publisher is a dead control.

## Goals

- Instagram publishing works against the current API for the app's credential model.
- Media reaches Instagram via a **user-configured S3-compatible bucket** (R2 / Backblaze / Minio),
  uploaded at publish time and deleted afterwards.
- Tokens keep the **existing paste workflow** (Meta dashboard, 60-day tokens) with honest expiry
  errors; no OAuth subsystem in this scope.
- Format options (Reel / Story / Feed) appear in the existing disclosure panel for Instagram.

## Non-goals

- In-app OAuth (`ASWebAuthenticationSession`), token auto-refresh, token introspection/probing.
- Carousels / multiple media items per Instagram post.
- Changing any other publisher; touching TikTok's private polling loop.
- Facebook visibility (documented as not implementable — format-controls spec decision 12).

## Design

### 1. Credentials & Settings

Instagram `PlatformCredential.extra` gains: `s3ApiEndpoint`, `s3Region`, `s3Bucket`,
`s3AccessKeyId`, `s3SecretAccessKey`, `s3PublicUrlBase` (template with `{key}`; default
`{apiEndpoint}/{bucket}/{key}` — R2's public bucket URL differs from its API endpoint).

- Settings' Instagram section grows these fields under a "Media hosting" subheader; help text
  covers one-time bucket setup per provider and the 60-day token lifecycle.
- **Validation:** all-or-nothing per group — any S3 field set requires all set; partial config
  fails at save with a clear error, not at publish time.
- **Expiry:** no probing in v1. Graph code 190 maps to "Instagram token expired — re-paste in
  Settings". `PlatformCredential.expiresAt` stays unused for now.

### 2. MediaHost seam + S3 uploader

```swift
protocol MediaHost: Sendable {
    func upload(data: Data, filename: String, contentType: String) async throws -> URL
    func delete(publicURL: URL) async   // best-effort privacy cleanup
}
```

- `S3MediaHost`: `PUT {apiEndpoint}/{bucket}/{key}` with SigV4 header; key = `UUID + extension`;
  public URL rendered from `s3PublicUrlBase`. `URLSession` injectable (default `.shared`) for
  stubbed tests.
- **SigV4 signing is a pure function** verified against AWS's official SigV4 test vectors —
  the highest-value test here; no network needed.
- `FakeMediaHost` (test utility) records uploads/deletes, returns deterministic URLs.
- **Cleanup:** after a terminal publish state the host deletes the object best-effort; delete
  failures log, never fail the publish. `delete(publicURL:)` re-derives the key from the URL path;
  bucket mismatch is a no-op log.

### 3. Publisher rewrite

Flow: resolve format (selection, else smart default video → `REELS`, image → `IMAGE`, Story →
`STORIES`) → upload via `MediaHost` → container `POST {graph.instagram.com}/{apiVersion}/me/media`
(`media_type`, `image_url`/`video_url`, `caption`) → `POST /me/media_publish` → poll container
status (new small poller reusing `RetryPolicy.asyncPolling`; TikTok keeps its current loop,
untouched) →
`GET /{media_id}?fields=permalink` for the result URL.

- `apiVersion` is a pinned constant, bumped only after re-verification against Meta docs.
- **Errors:** code 190 → token-expired message; container `status_code` ERROR → Meta's message;
  otherwise wrap with request id when present.
- **Multiple media items:** fail with "publish one media item per Instagram post" (carousels out
  of scope).
- **Increment 3 falls out:** `InstagramPublisher.supportedOptions` becomes `[.format]`; the
  existing disclosure panel grows a Format row with no panel changes. `FormatLimit` gains
  `requiresVideo` for `.reel`; `validate(selection:mediaFacts:)` gains `.formatRequiresVideo`
  (no video attached + `.reel` → issue); compose disables the choice accordingly.

### 4. Docs, help, tests, rollout

- `PlatformHelpContent` (Instagram) rewritten to the real flow; `Configuration.md` Instagram
  section updated with a refreshed "Last verified" stamp.
- Tests: SigV4 AWS vectors; `S3MediaHost` request shape + URL template via stubbed `URLProtocol`;
  publisher flow against `FakeMediaHost` + stubbed session (container params per format, publish,
  poll, permalink, 190 mapping, multi-media error); `validate` `.formatRequiresVideo`. No new UI
  tests (panel gating already covered).
- Rollout: one workstream — one spec, one plan, one PR off `main`.

## Decisions log

1. **2026-12-06 — Media delivery: user-configured S3-compatible bucket** (over per-post public
   URLs and deferral). *Why:* good ongoing UX without anonymous public hosting of personal photos;
   one-time setup. *Cost if wrong:* users without an S3-compatible store can't publish to Instagram
   (clear error, documented).
2. **2026-12-06 — Authorization: keep the paste workflow** (over in-app OAuth and paste-now/OAuth-
   later). *Why:* the Settings field already exists; Meta dashboard generates 60-day tokens; the
   OAuth subsystem is a classic bug source and subsumes the paste path later anyway. *Cost if
   wrong:* manual re-paste every ≤ 60 days.
3. **2026-12-06 — Storage shape: generic S3-compatible with in-app SigV4** (over Supabase-only REST
   and user-operated upload endpoint). *Why:* works with whatever bucket the user has. *Cost if
   wrong:* SigV4 client code (~100 lines, vector-tested).
4. **2026-12-06 — Structure: `MediaHost` seam + S3 implementation** (over extending the publisher
   in place and a closure seam). *Why:* hosting is its own concern; testable in isolation;
   swappable. *Cost if wrong:* one extra protocol type.
5. **2026-12-06 — No token probing in v1; expiry surfaces as mapped errors.** *Why:* avoids an
   introspection dependency whose endpoint shape is unverified. *Cost if wrong:* users discover
   expiry at publish time (friendly message mitigates).

## Open items / to verify at implementation

- Dashboard-generated token scope names for IG Login content publishing (help text names them
  generically until verified).
- The pinned `apiVersion` value (verify against current Meta docs at implementation; WebFetch has
  been unavailable all session — verify via search or in-browser).
- R2 SigV4 region convention (`auto`); Backblaze/Minio public-URL bases; polling cadence vs Meta
  container processing times.
- Whether container creation accepts `caption` on all `media_type` values as documented.

## References

- `docs/superpowers/specs/2026-12-06-publish-format-controls-design.md` (increments 3/4 context,
  decision 11 capability gating, decision 12 Facebook finding)
- `Configuration.md` — Instagram section (to be updated by this workstream)
- Meta: [Access token](https://developers.facebook.com/documentation/instagram-platform/reference/access_token/),
  [Refresh access token](https://developers.facebook.com/documentation/instagram-platform/reference/refresh_access_token/),
  [OAuth authorize](https://developers.facebook.com/documentation/instagram-platform/reference/oauth-authorize/)
- Apple: [ASWebAuthenticationSession](https://developer.apple.com/documentation/authenticationservices/aswebauthenticationsession)
  (future OAuth work, not this spec)
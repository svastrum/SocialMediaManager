# YouTube OAuth rework — design spec

**Date:** 2026-12-06
**Branch context:** increment 4 of `docs/superpowers/specs/2026-12-06-publish-format-controls-design.md`
("YouTube `.visibility` with the OAuth rework"). Follows the Instagram Login rework (PR #8, merged).

## Context

The current `YouTubePublisher` authenticates with the platform's API key sent as
`Authorization: OAuth <apiKey>` — an API key is not an OAuth token, so uploads can never succeed.
It also hardcodes `privacyStatus: "private"` and then polls for `public`/`unlisted`, a state it
can never reach. Google requires OAuth 2.0 for video uploads; an API key only grants public-data
access (already documented in `Configuration.md` section 1).

Everything else is in place from increments 1–2: YouTube's capability profile declares
`visibilities: [.publicVisibility, .unlisted, .privateVisibility]` with
`defaultVisibility: .publicVisibility`, the compose disclosure panel renders visibility pickers,
`PlatformCredential` already carries `accessToken` / `refreshToken` / `expiresAt`, and
`pollForCompletion` + `RetryPolicy.asyncPolling` exist for status polling.

Research (2026-12-06, Google's native-app OAuth docs): PKCE S256 is the expected flow for
installed apps; refresh tokens are always issued for installed apps and valid until revoked;
custom-scheme redirects are supported (the deprecation applies to Android/Chrome, not iOS);
`ASWebAuthenticationSession` intercepts the callback itself, so a runtime-derived scheme needs no
Info.plist registration. Google's own AppAuth-iOS library validates the pattern; per the project's
no-dependencies rule it is hand-rolled here.

## Goals

1. A working YouTube upload path: system-browser OAuth (PKCE) → stored tokens → silent refresh →
   resumable upload → processing-status poll → permalink.
2. Activate YouTube's visibility picker (increment 4): user-chosen `privacyStatus`.
3. Settings UX: OAuth Client ID field + Connect/Reconnect button + connection status.
4. Honest docs: in-app help and `Configuration.md` rewritten for the OAuth setup.

## Non-goals

- Google Sign-In SDK / AppAuth integration (no external dependencies, ever).
- YouTube metadata/search features via API key (none exist; the API key field is removed).
- Thumbnail upload, playlists, captions/subtitles, monetization settings.
- Multi-video posts (first video only, as today) and image/text-only YouTube posts (existing
  honest `.failed` messages stay).
- Token probing/introspection endpoints (same ruling as the Instagram rework: expiry surfaces via
  mapped errors and proactive refresh).

## Design

### 1. Credentials & Settings

- YouTube's Settings section becomes: **OAuth Client ID** text field (stored as
  `extra["oauthClientId"]`), a **Connect Google Account** / **Reconnect** button, and a caption
  showing connection state ("Connected" when an access or refresh token exists).
- The **API Key field is removed**. Nothing else in the app calls `googleapis.com`; existing
  users' stored `apiKey` values simply become unused (no migration).
- Platform availability: YouTube appears in the compose platform list only when it is
  **configured and connected** — `oauthClientId` non-empty AND (`accessToken` or `refreshToken`
  non-empty). This keeps the existing "configured platforms only" filtering honest.
- All new user-facing strings go through `AppStrings`.

### 2. GoogleOAuthCoordinator

New `@MainActor` type, `Logic/GoogleOAuthCoordinator.swift`:

- `buildAuthURL(clientID:scope:state:codeChallenge:) -> URL` — pure function:
  `https://accounts.google.com/o/oauth2/v2/auth` with `client_id`, `redirect_uri`,
  `response_type=code`, `scope`, `state`, `code_challenge`, `code_challenge_method=S256`,
  `access_type=offline`, `prompt=consent`.
- PKCE: verifier = 64 random bytes, base64url (no padding); challenge = base64url(SHA256(verifier)).
  RNG injected for deterministic tests.
- `reverseClientIDScheme(clientID:) -> String` — pure function:
  `1234-abc.apps.googleusercontent.com` → `com.googleusercontent.apps.1234-abc`.
- `redirectURI(clientID:) -> String` — `"\(scheme):/oauth2redirect"`.
- `runConsent(authURL:callbackScheme:) async throws -> URL` — wraps
  `ASWebAuthenticationSession`; the session type is behind an injectable closure so tests fake it.
  The callback scheme is derived at runtime (no Info.plist entry; the session intercepts it).
- `exchangeCode(code:clientID:verifier:redirectURI:)` and `refreshToken(clientID:refreshToken:)`
  — POST `https://oauth2.googleapis.com/token` (form-encoded; no client secret for iOS clients).
- Scopes: `https://www.googleapis.com/auth/youtube.upload` +
  `https://www.googleapis.com/auth/youtube.read-only` (least privilege; read-only covers status
  polling — see open items).
- On success the coordinator writes `accessToken`, `refreshToken`, `expiresAt = now + expires_in`
  into the YouTube `PlatformCredential` via `KeychainHelper`, preserving `extra`.
- `state` parameter: random value echoed back and compared on callback (CSRF guard).

### 3. Publisher rewrite

`YouTubePublisher` rewritten; `supportedOptions` becomes `[.visibility]`:

1. **Guards**: client ID + token present; exactly one video item (first video used, as today);
   image-only/text-only keep the existing honest failures.
2. **Token freshness**: if `expiresAt` is within 5 minutes or past, refresh first. On a 401 /
   `invalid_grant` from any call, refresh once and retry the call; a failed refresh maps to
   "Google authorization expired — reconnect in Settings".
3. **Title**: `post.title`, else first line of content, else `"Untitled video"`; truncated to 100
   chars (YouTube requires a non-empty title ≤ 100).
4. **Visibility**: `selection.visibility ?? profile default` → `privacyStatus`
   (`public` / `unlisted` / `private`). The profile default is already `.publicVisibility`
   (increment 1); no new publisher-level default is introduced.
5. **Resumable upload**:
   - `POST https://www.googleapis.com/upload/youtube/v3/videos?uploadType=resumable&part=snippet&part=status`
     with `Authorization: Bearer`, `X-Upload-Content-Length: <byte count>`, JSON body
     `{snippet: {title, description}, status: {privacyStatus}}` → 200 + `Location` header.
   - `PUT <Location>` with the video bytes, `Content-Type: video/mp4` (container sniffing is
     YAGNI — YouTube transcodes) → video resource JSON with `id` and `status.processingStatus`.
6. **Polling**: existing `pollForCompletion` with `RetryPolicy.asyncPolling`, checking
   `GET https://www.googleapis.com/youtube/v3/videos?part=status&id=<id>` (Bearer token, no API
   key) for `status.processingStatus == "processed"`. The old bug (polling for public/unlisted
   while hardcoding private) dies with this rewrite. Permalink:
   `https://www.youtube.com/watch?v=<id>`.
7. **Error mapping**: 401 → refresh-and-retry once, then the reconnect message; 403 (quota or
   unverified-app restrictions) → surfaced with the API's message; missing `Location` / `id` →
   honest errors. New `YouTubeError` cases replace the API-key ones.

### 4. Docs, help, tests, rollout

- **PlatformHelpContent**: YouTube content rewritten — create an iOS-type OAuth client with bundle
  ID `com.azona.productivity.SocialMediaManager`, enable YouTube Data API v3, paste the client ID,
  tap Connect. The API-key instructions are removed (the note about OAuth-for-uploads becomes the
  whole story).
- **Configuration.md**: section 1 rewritten for the OAuth client setup; the credentials table
  swaps `apiKey` for `extra.oauthClientId` and documents `accessToken`/`refreshToken`/`expiresAt`.
- **Tests**:
  - Pure: PKCE verifier/challenge (injected RNG), reverse-client-ID derivation, redirect URI,
    auth-URL construction, privacyStatus mapping, title fallback/truncation.
  - Stubbed network (inside a serialized suite — the `StubbedNetworkSuite` lesson): token exchange
    request shape, refresh-on-expiry, refresh-on-401-retry, resumable two-step upload, poll to
    `processed`, error mapping. `runConsent` is faked via injection.
  - `SupportedOptionsTests`: YouTube → `[.visibility]`.
  - UI test: Settings shows the Client ID field and Connect button (presence only — consent can't
    complete headless); existing `scrollUntil` virtualization guard applies.
- **Rollout**: single increment on a feature branch + PR against main, as with PR #8.

## Decisions log

1. **2026-12-06 — System-browser OAuth (PKCE), not paste-tokens.** *Why:* Google has no
   dashboard token generator (unlike Meta); pasting would mean the OAuth Playground dance and
   hourly re-pastes. One-time consent + silent refresh is the standard iOS pattern. *Cost if
   wrong:* more setup code than a paste flow.
2. **2026-12-06 — Hand-rolled OAuth on ASWebAuthenticationSession, no AppAuth/GoogleSignIn.**
   *Why:* project rule — no external dependencies. *Cost if wrong:* ~150 lines we'd otherwise
   inherit.
3. **2026-12-06 — Runtime-derived reverse-client-ID scheme, no Info.plist registration.** *Why:*
   the client ID is user-pasted at runtime; ASWebAuthenticationSession intercepts the callback
   itself. *Cost if wrong:* if iOS routing ever requires registration, fall back to a static
   declared scheme (open item below).
4. **2026-12-06 — Resumable upload, not in-memory multipart.** *Why:* Google's documented path for
   reliable uploads; multipart buffers the whole video twice. *Cost if wrong:* two requests instead
   of one.
5. **2026-12-06 — API key field removed, not kept.** *Why:* nothing else uses it; a dead field is
   clutter. *Cost if wrong:* users wanting public-data queries must re-add it later.
6. **2026-12-06 — YouTube available only when configured AND connected.** *Why:* an unconnected
   YouTube row would always fail; the existing filter is "can this platform publish right now".
   *Cost if wrong:* users see YouTube disappear until they connect (help text explains).

## Open items / to verify at implementation

- Whether `youtube.upload` alone suffices for `videos.list` status polling; if so, drop
  `youtube.read-only` from the scope list.
- Whether Google's iOS-type client accepts the reverse-client-ID redirect without any console
  configuration beyond the bundle ID (expected yes per native-app docs; verify during first
  manual run).
- `access_type=offline` + `prompt=consent` reliably returning a `refresh_token` for iOS clients.
- Whether `Content-Type: video/mp4` is accepted for `.mov` sources from Photos (expected yes —
  YouTube transcodes).
- Unverified-app restrictions: until the Google Cloud OAuth consent screen passes verification
  (or the user's account is a test user), uploads may be limited — document in help text.

## References

- `docs/superpowers/specs/2026-12-06-publish-format-controls-design.md` (increment 4 definition)
- `docs/superpowers/specs/2026-12-06-instagram-login-rework-design.md` (precedent: MediaHost
  seam, stubbed-network testing, verify-at-implementation markers)
- Google: OAuth 2.0 for native apps — https://developers.google.com/identity/protocols/oauth2/native-app
- Apple: ASWebAuthenticationSession —
  https://developer.apple.com/documentation/authenticationservices/aswebauthenticationsession
- Existing code: `Logic/Publishers/YouTubePublisher.swift`, `Logic/Publishers/RetryPolicy.swift`
  (`pollForCompletion`), `Logic/PlatformCredential.swift`, `CustomViews/SettingsView.swift`
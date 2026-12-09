# Roadmap — outstanding items

> Living document — last updated 2026-12-09. The format-controls program, App Store prep
> increments 1–4 and 6a/6b, and the 4-phase accessibility/HIG pass are all COMPLETE; what
> remains is user-side (see `docs/USER-ACTIONS.md`) plus the parked macOS-DMG increment.
>
> **Repository note (2026-12-09):** PR numbers referenced in these docs (#1–#24) belong to
> the pre-reset repository history — the repo was recreated with a single fresh commit that
> day, and those PR pages no longer exist. The increments themselves, and their outcomes,
> are all preserved in this document and in `docs/superpowers/`.

## App Store prep program (in progress)

Agreed order (2026-12-06): (1) file-backed media / memory stability → (2) review prep + privacy
manifest/labels → (3) iPad polish → (4) universal/Mac decision → (5) macOS DMG via GitHub Releases
→ (6) smaller UX items (requests 9–12). Increment 6 (the UX track: 6a + 6b) is COMPLETE as of
2026-12-08. The accessibility/HIG pass — an unscheduled candidate until 2026-12-08 — ran as a
4-phase program and is COMPLETE (2026-12-09): 15-finding audit (3 HIGH / 7 MED / 5 LOW),
Phases 1–4 = PRs #20/#21/#22/#23; manual-verification markers remain in the phase PR bodies.

- [x] **Increment 1 — file-backed media** (PR #10, merged 2026-12-07): media lives in
      Application Support files; publishers stream from disk; launch orphan sweep; no migration
      (new app — upgrade concerns moot per user, 2026-12-07).
- [x] **Increment 2 — review prep + privacy** (PR #11, merged 2026-12-07): privacy manifest
      (C617.1 only), policy/support pages + Pages workflow, submission worksheet
      (`docs/appstore/submission-prep.md`), https-only hosting validation, Keychain
      accessibility hardening. Pages BLOCKER RESOLVED 2026-12-07 (repo made public; site live at
      https://svastrum.github.io/SocialMediaManager/); FILL IN placeholders still pending (contact
      email, support channel, review Google account).
- [x] **Increment 3 — iPad polish** (PR #12, merged 2026-12-07): NavigationSplitView
      sidebar/detail with ID-based selection, 600pt detail column, ⌘N/⌘, shortcuts, iPad UI suite
      (4 tests) on an iPad Pro simulator destination. Also fixed in-branch: pre-existing
      post-delete crash (mutual `.cascade` cycle → child `.nullify`). Manual marker: functional
      keyboard-shortcut test (no headless keyboard injection).
- [x] **Increment 4 — native macOS target** (PR #13, merged 2026-12-07): SwiftUI
      multiplatform build (macOS 26.0+, arm64-only per user decisions), six audited UIKit call
      sites ported behind `#if canImport(UIKit)` via a shared PlatformImage bridge, and
      `scripts/build-mac.sh [beta|release]` producing decoupled Mac packages (the seam increment 5
      extends with signing/notarization/DMG). Manual markers: Mac OAuth consent run (new
      presentation-anchor branch); physical-Mac interaction smoke (screenshot/interaction
      permissions not granted headlessly). Sandbox active with zero denials — re-verify under real
      workloads in increment 5.
- [ ] **Increment 5 — macOS DMG packaging** (next: Developer ID + notarization + DMG + GitHub
      Releases upload on top of `scripts/build-mac.sh`).
- [x] **Increment 6a — post UX: timestamps + drafts** (PR #14, merged 2026-12-07):
      editable timestamps (metadata-only per user decision), draft lifecycle (Save as Draft with
      no platforms, Draft badge, Edit & Publish in place with frozen media per spec decision 3).
- [x] **Increment 6b — post UX: editor** (PR #15, merged 2026-12-08): requests 11–12 done —
      UITextView-backed content editor (system Writing Tools attach automatically, request 12) +
      Bold/Italic/List/Link formatting toolbar inserting markdown conventions as PLAIN TEXT via a
      pure unit-tested `MarkdownFormatting.insertMarker` core (request 11). Storage stays
      `content: String`; character limits untouched (overflow allowed-and-shown-red per spec
      decision 4); macOS keeps a `TextEditor` fallback so the multiplatform build stays green (no
      Writing Tools claimed there). Manual markers: Writing Tools menu on a real device; iPad
      hardware-keyboard toolbar UX; macOS fallback smoke.
- [x] **Accessibility/HIG pass** (approved 2026-12-08; audit: 15 findings — 3 HIGH / 7 MED / 5 LOW;
      findings + decisions in `.superpowers/sdd/2026-12-08-accessibility-audit/`): 4 phases, each its
      own increment — Phase 1 VO names & traits (A1, A3-1, A4, A5-trait) PR #20; Phase 2 forms &
      Dynamic Type (A2, A6, A7) PR #21; Phase 3 targets & contrast (A8, A9, A10, A3-2/3, A15)
      PR #22; Phase 4 polish (A11–A14) PR #23 — all merged 2026-12-09. All 15 findings addressed;
      manual-verification markers remain in the phase PR bodies and are consolidated, with every
      other user-side step, in `docs/USER-ACTIONS.md`.

## 1. Manual verification markers (YouTube OAuth, PR #9)

Needs a real Google account / physical device:

1. **Real-device consent run** — ASWebAuthenticationSession → Google consent → callback → token
   exchange has only fake-runner coverage headless. Highest priority of this group.
2. ~~Whether `youtube.upload` alone suffices for status polling~~ RESOLVED 2026-12-08 from the
   v3 discovery document: `videos.list` does NOT accept `youtube.upload` — both scopes are
   required. Related fix in the same branch: the read scope's canonical spelling is
   `youtube.readonly` (no hyphen; Google's scope directory does not list `youtube.read-only`).
3. iOS-type OAuth client accepting the runtime-derived reverse-client-ID redirect.
4. `access_type=offline` + `prompt=consent` reliably returning a refresh token.
5. `Content-Type: video/mp4` accepted for `.mov` sources (expected yes — YouTube transcodes).
6. Unverified-app behavior: only test users can connect until the consent screen passes Google
   verification.

## 2. New feature requests (2026-12-06)

Each large item needs its own brainstorm → spec → plan cycle before implementation.

| # | Request | Notes / scope hints |
|---|---------|--------------------|
| 7 | **Universal app: iOS + iPadOS + macOS** | ✅ DONE via increments 3+4 — iPad polish (PR #12: NavigationSplitView sidebar/detail, ID-based selection, 600pt detail column) + native macOS target (PR #13: SwiftUI multiplatform per user decision, not Catalyst; UIKit sites ported behind `#canImport(UIKit)` via a PlatformImage bridge). |
| 8 | **macOS packaging → DMG** | DECIDED 2026-12-06: distribute via **GitHub Releases** (direct distribution), NOT Mac App Store. Developer ID signing + notarytool + hardened runtime; `hdiutil`/create-dmg build step; no MAS sandboxing/entitlements needed. |
| 9 | **Post timestamps visible + editable** | ✅ DONE in increment 6a (metadata-only edit per user decision; visibility already existed on tiles/detail). |
| 10 | **Save as draft with no platforms selected** | ✅ DONE in increment 6a (isDraft model state, Save-as-Draft flow, badge, edit-and-publish; list filtering deferred as v1 scope guard). |
| 11 | **Description textbox formatting controls** | ✅ DONE in increment 6b (formatting toolbar inserts markdown conventions — bold/italic/list/link — as PLAIN TEXT at the cursor via a pure unit-tested core; plain-String storage per spec decision 1 since all six platforms render plain text; no per-platform transformation). |
| 12 | **Siri Writing Tools in description textbox** | ✅ DONE in increment 6b (content field is a UITextView wrapper — the system Writing Tools menu attaches automatically; macOS TextEditor fallback keeps the build green without Writing Tools). |

## 3. Accepted residuals (documented, deliberately not fixed)

From the YouTube OAuth program's reviews:

- `requiredCredentials` requires `accessToken` where the spec said "OR refreshToken" (unreachable
  in practice — connect always writes both).
- No token refresh *during* the ~10-minute processing poll window (mid-poll expiry → timeout).
- `performRefresh` doesn't distinguish network errors from revoked grants (both → "reconnect").
- Connect persists ALL platforms' draft edits, not just YouTube (pre-existing Save pattern).
- Cosmetic: window-less anchor fallback, "Google Sign-In" alert title reused for validation
  errors, duplicated invalid-client-ID message, `attempts: 1` on guard failures.
- ~~Stubbed refresh tests write to the simulator's `apiKey_YouTube` keychain entry (harmless).~~
  FIXED 2026-12-08: no longer harmless — that write was the pollution vector behind the
  PlatformSetupUITests full-run flake (YouTube spuriously "configured" on a shared clone;
  PR #15's first iPhone run failed 2 filter tests on it). All stubbed constructions now inject
  a no-op `onTokenRefresh`, and the two filter tests clear every platform's credentials before
  asserting (plus a seeded-pollution regression test).

## 4. Future-work candidates

- ~~YouTube capability profile has `maxVideoSeconds: nil` / `maxMediaBytes: nil`~~ DONE 2026-12-08
  (framing A): the profile now carries YouTube's true hard ceilings — `maxVideoSeconds: 43200`
  (12 h) and `maxMediaBytes: 256 GB` (YouTube Help 71673) — enforced via the existing
  `mediaIssues` path. The 15-min unverified cap is account state, not platform state, so it is
  deliberately not encoded (it would falsely block verified accounts).
- YouTube Shorts guidance (≤180 s as a discoverability hint, not a hard limit) — deferred future
  candidate (framing C from the 2026-12-08 limits discussion).
- Instagram carousels unsupported (documented in-app).
- Instagram `apiVersion` pin (v27.0) and YouTube OAuth scopes need periodic re-verification
  against provider docs (both have verify-at-implementation history). Re-verified 2026-12-08:
  v27.0 is still current (released 2026-11-04, no v28.0); the scope re-verification found a
  spelling bug (`youtube.read-only` → canonical `youtube.readonly`, fixed — see marker #2).
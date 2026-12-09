# Publish format controls — design spec

**Status:** Approved in brainstorm 2026-12-06 (sections 1–4); pending owner review.
**Scope:** Compose-time platform format compatibility + per-platform publish options, shipped in
capability-driven increments across iOS, iPadOS, and macOS.

## Context

The app publishes the same media to every selected platform. Platforms differ in accepted video
duration, aspect ratio, and media rules; some offer publish-format or visibility choices through
their APIs while others classify automatically or offer no choice at all:

- **YouTube**: Shorts = vertical/square video ≤ 3 min, classified **automatically** (no API flag);
  long-form up to 12 h (verified accounts). Uploads require OAuth 2.0 — the current publisher's
  API-key path is invalid for uploads.
- **Instagram**: Basic Display API discontinued 2024-12-04; current path is Instagram API with
  Instagram Login. The current publisher targets the dead Basic Display request format. Uploaded
  Reels up to ~15 min; media-only platform.
- **TikTok**: ≤ 10 min via the Content Posting API (the path the app uses).
- **X**: 140 s free tier; up to 4 h Premium (web/iOS). The app currently publishes text-only.
- **Facebook**: long-form supported via Graph API.
- **Telegram**: no practical length limit; Bot API caps uploads at 50 MB.

Per-platform limits with verification date and sources: `Configuration.md`, "Media & Format
Limits". These limits moved materially in 2024–2026 (Shorts 60 s → 3 min; Basic Display shutdown;
Reel length increases; X portal and pricing change), which is why the doc carries a "last
verified" stamp and this spec requires re-verification of open caps before implementing them.

## Goals

- Tell the truth at compose time about what each selected platform will accept, and why.
- Offer per-platform publish options (format, visibility) exactly where the platform API offers
  a choice; predict automatic classifications instead of offering fake choices.
- Prevent impossible selections at compose time with clear, media-specific reasons.
- Ship in increments where no control is ever visible that its publisher cannot honor.
- Render natively and idiomatically on iOS, iPadOS, and macOS (universal app requirement).

## Non-goals

- Media transformation (trim / crop / pad to platform formats) — deferred to a later, explicit,
  user-invoked feature (decision 7).
- Fixing the YouTube OAuth and Instagram Login publisher reworks themselves — prerequisite
  workstreams with their own specs; this feature gates its increments behind them.
- Editing selections after post creation; scheduling; per-platform audiences beyond the
  visibility option kind.
- Deciding Mac packaging (Catalyst vs designed-for-iPad vs native) — separate workstream
  (decision 9).

## Design

### 1. Data model & format profiles

`SocialPlatform` gains a declaration-site profile (same pattern as `requiredCredentials`):

```swift
struct PlatformPublishCapabilities {
    var formats: [PublishFormat] = []      // choices the platform API offers; empty = no choice
    var defaultFormat: PublishFormat?      // smart default when the user doesn't choose
    var visibilities: [Visibility] = []    // e.g. .public/.unlisted/.private (YT), .friends (TikTok)
    var defaultVisibility: Visibility?
    var formatLimits: [PublishFormat: FormatLimit]  // per-format duration/aspect caps
}
```

- `formats` populated only where the API offers a choice: Instagram `[.reel, .story, .feedVideo]`,
  Facebook `[.reel, .video]`; empty for YouTube, TikTok, X, Telegram.
- `visibilities` populated for YouTube, TikTok, Facebook; empty elsewhere.
- `predictedYouTubeClassification(media:) -> .short | .regular` is a pure function
  (vertical/square ≤ 180 s ⇒ `.short`) used for the badge and warnings — never a selectable option.
- `formatLimits` carries per-format caps for validation; every cap carries a verification date in
  code comments, same discipline as `Configuration.md`.
- Pure, simulator-free testability: `validate(selection:media:) -> [ValidationIssue]` has the
  same shape as `isConfigured` and tests without a device.

**Per-post storage**: a Codable `Data` blob attribute on `SocialMediaPost` —
`publishOptions: [SocialPlatform: PlatformPublishSelection]`, where a selection holds optional
format + visibility. Value data, not entities: no schema churn, no queries needed, cascade-delete
free with the post. Rejected: a child `@Model` per option (overkill for value data).

### 2. Compose UI — per-platform disclosure panel

- **Disclosure only where it matters**: a chevron appears only on *selected* platforms whose API
  offers ≥ 1 option kind. Unselected rows stay plain.
- **Collapsed summary**: a muted trailing label shows the effective choice ("Reel", "Public") so
  state is readable without expanding. Default is the smart classification (vertical ≤ 3 min ⇒
  Reel); the summary reflects the default until the user changes it.
- **Row gating**: the Format row appears only when a video is attached; Visibility rows are
  media-independent and always available for supported platforms.
- **YouTube**: prediction badge ("→ Short") plus a one-line explanatory caption
  ("2:40 vertical → classified as a Short"). No picker, ever (decision 5).
- **Validation**: incompatible choices are disabled in the picker with a reason caption stating
  the limit and the media's actual value ("Story: video is 2:40 — Story clips are limited to
  ~60 s"). The publish-time failure reason remains as backstop for server-side rejections
  (decision 10).
- **Layout choice**: per-platform disclosure (B), over inline segmented pickers (A: rows grow
  tall, only fits 2–3 options) and per-platform options sheets (C: least discoverable, weakest on
  iPad/Mac) — decision 3. Matches Apple HIG "Disclosure controls" and "Lists and tables".
- **Universal rendering**: one implementation, native per platform — inline disclosure on
  iOS/iPad; disclosure triangles with pop-up-button pickers on Mac; HIG's Mac *inspector* is the
  escape hatch if per-platform settings outgrow inline space. No `#if os` branching in the panel.
- **A11y**: real expand/collapse VoiceOver semantics; each option row reads as one group including
  its reason caption; Dynamic Type reflow with segmented pickers switching to menu-style at large
  sizes; ≥ 44 pt targets on iOS/iPad; full keyboard navigation on Mac.

### 3. Publish flow & capability-driven rollout

- **Selections travel on the post**: publishers read their selection via
  `post.selection(for: platform)`. Rejected: a `selection:` parameter on `PublishingService`
  (churns six publishers plus test mocks for data already on the post).
- **Publisher-declared capabilities gate the UI**: each `PublishingService` implementation
  declares which option kinds it honors (e.g. `[.visibility]` for TikTok once wired). The compose
  panel renders profile ∩ publisher capability, queried from a shared publisher registry (today
  `SocialMediaPublisher` is constructed ad hoc per action; the registry gives compose a stable
  source of truth).
- **Increment order**:
  1. Model + profiles + validation + YouTube prediction badge/caption. No option rows yet.
  2. TikTok + Facebook visibility (request-param changes; publishers declare `.visibility`).
  3. Instagram `.format` (Reel/Story/feed) with the Instagram Login rework.
  4. YouTube `.visibility` with the OAuth rework.
- **No feature flags**: option rows appear exactly when their publisher declares support, so no
  dead control can ship.
- **Planning**: implementation may span multiple implementation plans, one per increment;
  increment 1 is the first and is independent of the publisher reworks.
- **Error handling**: media changes re-validate selections (incompatible → reset to the smart
  default with a caption); a selection that slips through produces a `.failed`
  `PublicationResult` with a human reason through the existing results plumbing; server
  rejections surface as today.

### 4. HIG conformance & test matrix

- iOS/iPad: disclosure controls, grouped lists, system pickers and materials (Liquid Glass);
  re-tested under iOS 27's adjustable glass appearance.
- iPad: same inline pattern inside regular-width forms; no popover branching.
- Mac: native disclosure triangles + pop-up-button pickers; inspector as future escape hatch.
- Unit tests: validation, prediction, capabilities, selection encode/decode (pure, simulator-free).
- Publisher tests: request params per option kind (TikTok privacy param, Instagram media type)
  against mocked URLSession.
- UI tests (extend `PlatformSetupUITests`): panel gating, disabled-option captions, badge,
  collapsed summary. iPad and Mac legs join the matrix with the universal workstream.

## Decisions log

1. **2026-12-06 — Document platform media/format limits in `Configuration.md`** with an explicit
   "Last verified" date; re-verify before relying on them. *Why:* limits changed materially in
   2024–2026; stale docs had already misled the implementation.
2. **2026-12-06 — Three-layer model** instead of static validation alone: (1) format profiles
   (validation + filtering, `eligible = configured ∧ format-compatible`); (2) classification
   transparency (YouTube badge, no fake choice); (3) publish intent (optional per-post options).
   *Rejected:* validation-only (no user control); auto-transformation pipeline (see decision 7).
3. **2026-12-06 — Compose UI: per-platform disclosure panel (layout B).** *Rejected:* inline
   segmented picker (A); per-platform options sheet (C). *Why:* B keeps rows compact, grows to
   additional option kinds, matches HIG disclosure guidance, and behaves identically across
   iPhone/iPad; a Mac build can graduate to an inspector without rethinking the model.
4. **2026-12-06 — Options panel is data-driven**, not hardcoded per control kind: one row per
   option kind declared by the platform's capabilities, shown only where supported. "Audience"
   folds into *visibility* where applicable; Instagram/X/Telegram offer none.
5. **2026-12-06 — YouTube gets a prediction badge, never a picker.** Classification is automatic
   from duration + aspect ratio; a "publish as Short" setting would be a lie.
6. **2026-12-06 — Sequencing: capability-driven increments.** *Rejected:* shipping the full panel
   with unwired publishers (dead controls are a trap); big bang after both publisher reworks (UI
   waits on the two largest backend tasks).
7. **2026-12-06 — No media transformation in v1.** Trimming/cropping is a later, explicit,
   user-invoked feature — not silent publish-time rewriting.
8. **2026-12-06 — Data layer**: `publishCapabilities` profile on `SocialPlatform`; pure
   `validate(selection:media:)` and `predictedYouTubeClassification(media:)`; per-post selections
   as a Codable `Data` blob on `SocialMediaPost`. *Rejected:* child `@Model` per option.
9. **2026-12-06 — Universal app: iOS, iPadOS, macOS.** UI patterns size-class and platform
   agnostic; one disclosure implementation rendered natively per platform; test matrix gains a Mac
   leg. *Open:* Mac packaging approach (Catalyst / designed-for-iPad / native) — separate
   workstream.
10. **2026-12-06 — Validation: disable incompatible choices + reason caption**, publish-time
    failure reason as backstop. *Rejected:* allow-with-warning (guarantees a failure the UI knew
    about); auto-correct (surprising silent fallback on a visible choice).
11. **2026-12-06 — Publish flow**: selections on the post; publisher-declared capabilities gate
    the UI via a shared registry; increments as listed in section 3; no feature flags.

12. **2026-12-06 — Facebook visibility is not implementable; do not build it.** Investigation:
    the Graph API documents a `privacy` parameter for user-feed and group-feed writes, but no
    audience/privacy parameter for **Page** post writes — Page posts are public content (Meta's
    Page Feed / Pages API docs describe no audience control; the `privacy` field on the Post
    object is read-side). Shipping a Facebook visibility picker would require an undocumented
    parameter, i.e. a control that may silently do nothing — forbidden by decision 6/11. The
    capability plumbing stays generic so future platforms (or a future Meta API change) can add
    `.visibility` without rework. Evidence: developers.facebook.com Page Feed and Pages API
    references, checked 2026-12-06 (WebFetch unavailable; search-level verification only).

## Open items / to verify at implementation

- Per-format caps not yet verified against current docs: Instagram Story video length, Instagram
  feed-video cap, Facebook Reel cap, and whether the current Instagram Login API still exposes a
  format choice (legacy Graph API did: IMAGE / VIDEO / REELS / STORIES).
- Instagram Login rework and YouTube OAuth rework scopes (prerequisites for increments 3 and 4).
- TikTok 24 h access-token expiry interaction with any option that lengthens upload time.
- Mac packaging approach (separate workstream; decision 9).

## References

- `Configuration.md` — "Media & Format Limits" (verified 2026-12-06) and per-platform setup sections.
- Apple HIG: [Disclosure controls](https://developer.apple.com/design/human-interface-guidelines/disclosure-controls),
  [Lists and tables](https://developer.apple.com/design/human-interface-guidelines/lists-and-tables),
  [Liquid Glass](https://developer.apple.com/documentation/technologyoverviews/liquid-glass),
  [WWDC26 design guide](https://developer.apple.com/wwdc26/guides/design/).
- Brainstorm mockups (layout comparison A/B/C and panel detail):
  `.superpowers/brainstorm/22051-1796515905/content/`.
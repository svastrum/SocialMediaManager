# Post UX 6a — timestamps & drafts — design spec

**Date:** 2026-12-07
**Context:** Increment 6a of the App Store prep program's UX track (ROADMAP requests 9–12,
split by user decision: 6a = timestamps + drafts; 6b = editor/Formatting/Writing Tools, its own
cycle). User decision on record: timestamp changes are **metadata edits only** — no scheduled
publishing.

## Context

Surveyed 2026-12-07: `SocialMediaPost.timestamp` already exists and is ALREADY displayed
(`PostHexagonView` tile + `PostDetailView` date text) and used for list ordering
(`@Query(sort: \SocialMediaPost.timestamp)`). What's missing is any way to CHANGE it. There is no
draft concept: `canPost = !title.isEmpty && !selectedPlatforms.isEmpty && !isLoading`, so a post
cannot be saved without platforms. Compose creates a NEW post each time
(`PostEntryView.handlePost` inserts `SocialMediaPost`); posts are immutable after creation (no
edit path exists). Media is file-backed with ownership rules from increment 1
(`mediaFilesPersisted` guard; `MediaStore`).

## Goals

1. Users can change a post's timestamp (metadata edit; list reorders automatically).
2. Users can save a post as a DRAFT without selecting platforms; drafts are distinguishable,
   reopenable for edit-and-publish, and publish in place.
3. Zero regression to existing publish flows (iPhone + iPad suites stay green unchanged).

## Non-goals

- Scheduled/future publishing (user decision: metadata only).
- Editing NON-draft posts (they stay immutable, as today).
- Media editing during draft edit (media frozen — see decisions; a file-based media manager is
  future work).
- List filtering/sorting by draft state (badge only in v1).
- The rich-text editor / Writing Tools / formatting toolbar (6b).
- Mac-specific work.

## Design

### 1. Model

`SocialMediaPost` gains an additive stored property:

```swift
public var isDraft: Bool = false
```

SwiftData lightweight migration handles the added attribute (new app; dirty stores decode with the
default). `timestamp` stays `var` — already mutable at the model level.

### 2. Compose: Save as Draft

- New toolbar button **"Save as Draft"** (secondary placement), enabled when
  `(!title.isEmpty || !content.isEmpty || !previewMediaItems.isEmpty) && !isLoading` — note it
  does NOT require a title or platforms (unlike `canPost`, which gates "Post" as today).
- Action: insert the post with `isDraft = true`, `timestamp = .now`, media attached (files written
  by the existing `loadMediaPreview` path), then `modelContext.save()`; on success dismiss WITHOUT
  publishing. Save errors surface through the existing `saveError` alert path.
- "Post" button semantics unchanged (platform required, publish immediately, `isDraft = false`).
- Cancel-confirm logic (`shouldShowCancelConfirm` / `discardPreviewMedia` ownership guard) is
  unaffected: the draft path persists files via the post, and `mediaFilesPersisted`-style
  ownership applies — the draft save sets the same ownership state as a post save.

### 3. Draft display

- `PostHexagonView`: a "Draft" badge (capsule, caption font, secondary background) when
  `post.isDraft` — placed consistently with the existing title/timestamp layout; accessibility
  label included ("Draft").
- `PostDetailView`: when `post.isDraft`, the Delete button stays and a **"Edit & Publish"** button
  appears (toolbar primary action).

### 4. Edit & Publish (drafts only)

- "Edit & Publish" opens the compose flow in EDIT mode: title, content, and platform/option
  selections prefilled from the post; **existing media items stay attached as-is** (frozen — no
  re-pick, no new media in v1; documented limitation).
- On publish: the SAME post updates in place — `isDraft = false`, `publicationResults` updated,
  `timestamp` PRESERVED (creation date; the user can change it via §5). No duplicate post.
- A publish attempt clears `isDraft` regardless of outcome (publish-failure alerts behave as
  today); the post then behaves like any non-draft post (immutable, delete-only).
- Implementation note: compose currently always INSERTS a new post; edit mode threads an optional
  existing-post reference through `PostEntryViewModel`/`PostEntryView` (prefill + in-place update
  instead of insert). Exact seam decided in the plan against the current `handlePost` structure.

### 5. Timestamp editing

- `PostDetailView`: the existing date text (`Text(post.timestamp, style: .date)`) becomes tappable
  (or gets a small pencil affordance) revealing an inline `DatePicker` bound to
  `post.timestamp` with `onChange`/`onCommit` persistence via `modelContext.save()`.
- List order updates automatically (`@Query` sort). No scheduling semantics anywhere.

### 6. Testing

- Model: `isDraft` defaults false; additive-property sanity on an existing store (launch smoke
  covers migration).
- VM: draft-button enablement matrix (empty compose → disabled; content-only → enabled; loading →
  disabled); edit-mode prefill maps post fields onto the VM.
- UI (iPhone suite additions): compose → "Save as Draft" with NO platforms → post appears with
  Draft badge; tap draft → detail shows "Edit & Publish"; edit mode prefills title/content;
  publish updates in place (post count unchanged, badge gone). Timestamp: edit via detail → date
  text changes.
- Existing iPhone + iPad suites stay green unchanged (global constraint).

## Decisions log

1. **2026-12-07 — Metadata-only timestamps** (user decision). *Why:* reliable iOS scheduling is
   impossible (best-effort background only); metadata edit is honest and small. *Cost if wrong:*
   users wanting scheduling get it in a future increment with late-fire semantics.
2. **2026-12-07 — Split 6a/6b, 6a first** (user decision). *Why:* independent surfaces; smaller
   reviewable increments. *Cost if wrong:* two cycles instead of one.
3. **2026-12-07 — Media frozen during draft edit.** *Why:* prefilling media would require
   file→PhotosPickerItem mapping (impossible) or a new file-based media UI (6b+ scope). *Cost if
   wrong:* users who need different media delete the draft and recreate (documented in-app via
   help text? — no: documented in release notes only, v1).
4. **2026-12-07 — `isDraft` clears on publish ATTEMPT** (not success). *Why:* matches "Post"
   semantics; failure states already exist and are visible. *Cost if wrong:* a failed attempt
   demotes the draft badge even though nothing published.
5. **2026-12-07 — Timestamp preserved on republish.** *Why:* creation date is metadata; editing is
   an explicit user action (§5). *Cost if wrong:* published-date semantics blur (none today).
6. **2026-12-07 — Draft button does not require a title.** *Why:* drafts are scratch space;
   publish-time platform validation (existing) catches title problems per platform. *Cost if
   wrong:* a titleless draft published to YouTube fails at the API with its error (acceptable,
   honest).

## Open items / to verify at implementation

1. The exact prefill seam in `PostEntryView.handlePost`/`PostEntryViewModel` (insert-vs-update
   threading) — read current code before choosing; plan pins it.
2. SwiftData additive-attribute behavior on the dirty test simulators (launch smoke covers).
3. Draft badge layout inside the fixed-size hexagon (screenshot verification; may need the
   timestamp/title stack adjustment).
4. Whether "Save as Draft" belongs in the toolbar vs below the platform section (visual judgment
   at implementation; toolbar keeps the form scroll short).

## References

- `docs/ROADMAP.md` (requests 9–10; increment 6 split)
- Increment 1 (`docs/superpowers/specs/2026-12-06-file-backed-media-design.md`, PR #10) — media
  ownership rules this increment must respect
- Existing code: `Models/SocialMediaPost.swift`, `Posts/PostEntryView.swift`,
  `Posts/PostEntryViewModel.swift`, `Posts/PostDetailView.swift`, `Posts/PostHexagonView.swift`
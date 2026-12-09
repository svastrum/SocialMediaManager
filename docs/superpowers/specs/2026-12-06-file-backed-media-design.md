# File-backed media storage — design spec

**Date:** 2026-12-06
**Context:** App Store prep program, increment 1 of `docs/ROADMAP.md` (memory stability).

## Context

`MediaItem` stores every image and video as an in-memory `Data` column in SwiftData. Every
consumer materializes the full payload: compose previews, detail view (which even writes the video
to a temp file for `AVPlayer`), byte-limit checks, and all four media-publishing paths
(Instagram→S3 PUT, YouTube resumable PUT, TikTok multipart, Facebook photo/video multipart). A
large video upload holds the payload in RAM at several points at once — memory-pressure kills are
a store-review and crash-report risk.

Usage survey (2026-12-06, corrected after Task 7 review): `mediaItem.data` is read in
`PostEntryView` (3 construction sites + image/thumbnail preview), `PostEntryViewModel` (byte
totals), `PostDetailView` (image preview + `writeToTempFile` for video), `TikTokPublisher`,
`FacebookPublisher` (photo + video), `InstagramPublisher` (via `MediaHost.upload(data:)`),
`YouTubePublisher` (resumable PUT), `TelegramPublisher` (`sendPhoto` multipart — MISSED in the
original survey; added as plan Task 7b), `AVFoundationVideoMetadataExtractor.extract(from: Data)`.
Tests and sample data construct `MediaItem(data:type:)` at ~15 sites.

## Goals

1. Media bytes live on disk (`Application Support/media/`); SwiftData stores only a filename.
2. Publishers stream from disk (`URLSession.uploadTask(fromFile:)`) — no full-payload `Data` in
   RAM during publish.
3. Graceful degradation: a missing file yields a placeholder in UI and an honest `.failed` at
   publish; the app never crashes on legacy rows.
4. No orphaned files: explicit delete on post removal + launch-time sweep.

## Non-goals

- Migration of existing inline-`Data` posts (user decision 2026-12-06: pre-launch, test data only;
  legacy rows end up with `filename == nil` → graceful fallback).
- New user-facing features (no scheduling, drafts, or formatting — those are later ROADMAP items).
- Background upload queues / resume-across-launches (publish stays foreground, as today).
- iCloud/CloudKit sync of media.

## Design

### 1. MediaStore + model

- New `Logic/MediaStore.swift`:
  - `final class MediaStore: Sendable` with an injectable root directory (default
    `Application Support/media/`, created lazily).
  - `func save(data: Data, fileExtension: String) throws -> String` — writes
    `<UUID>.<ext>`, returns the filename.
  - `func url(for filename: String?) -> URL?` — nil for nil/empty filename or missing file.
  - `func delete(filename: String?)` — best-effort removal.
  - `func sweepOrphans(referencedFilenames: Set<String>)` — deletes files in the root not in the
    set; called at launch after the store loads.
  - `func size(of filename: String?) -> Int?` — via `FileManager` attributes (replaces
    `data.count` byte-limit checks).
- `MediaItem`: `var data: Data` → `var filename: String?`. Video-facts fields and relationships
  unchanged. `init(filename:type:)` replaces `init(data:type:)`; a test/sample helper writes
  fixture bytes through a MediaStore instance.

### 2. Composition & detail UI

- `loadMediaPreview` (PostEntryView): for each picked item, load `Data` once (PhotosPicker
  transfer), write it to MediaStore immediately, and keep only the `MediaItem` (filename) — views
  build thumbnails asynchronously from the file URL rather than retaining decoded bitmaps. Video
  thumbnails come from `AVAssetImageGenerator` on the file URL — the current "whole video Data as
  thumbnail" path is removed. `AVFoundationVideoMetadataExtractor` switches from
  `extract(from: Data)` to `extract(from url: URL)` (AVAsset on the file).
- Removing/cancelling a preview item deletes its file; a post saved then cancelled keeps files
  only while its MediaItems exist (sweep is the safety net).
- Byte-limit checks use `MediaStore.size(of:)`.
- `PostDetailView`: images via `UIImage(contentsOfFile:)` (async-loaded); videos via
  `AVPlayer(url:)` directly — `writeToTempFile(withExtension:)` is deleted.

### 3. Publishers (streaming)

`publish(post:credentials:)` signatures unchanged; each publisher resolves
`mediaItem.filename` → `MediaStore.url(for:)` and streams:

- **Instagram / S3** (`S3MediaHost`): `MediaHost.upload` becomes file-based
  (`upload(fileURL:filename:contentType:)`, replacing the `Data` variant — no other consumers);
  the PUT uses `uploadTask(fromFile:)`. The SigV4
  payload hash is computed by a **chunked** SHA256 over the file (CommonCrypto
  `CC_SHA256_Init/Update/Final`, 1 MB chunks — CryptoKit is one-shot and would defeat the goal),
  added as `S3SigV4.sha256Hex(fileURL:)`. `FakeMediaHost` mirrors the new method.
- **YouTube**: resumable PUT via `uploadTask(fromFile:)`; `X-Upload-Content-Length` from
  `MediaStore.size`.
- **TikTok**: guard-only change. Verified 2026-12-06: `publishVideo`/`publishImage` post JSON init
  requests and never upload media bytes (the `videoData`/`imageData` parameters exist solely for
  the `isEmpty` guard) — so TikTok switches from `.data.isEmpty` to a filename/size check.
  Real byte streaming for TikTok belongs to a future Content-Posting-API workstream, not here.
- **Facebook**: photo and video multipart bodies (both currently assembled fully in RAM) get the
  temp-file-then-stream treatment via `uploadTask(fromFile:)`.
- **Telegram** (added 2026-12-06 after the Task 7 review caught the survey miss): `sendPhoto`'s
  in-RAM multipart becomes the same temp-file-then-stream pattern; the multipart builder is
  generalized from Facebook's into a shared `MultipartBodyBuilder` (both formats are
  byte-identical in structure). Image items whose file cannot be resolved fail honestly
  ("Media file missing"); video-only posts keep today's text-fallback semantics (out of scope).
- **Missing file** → `.failed` with "Media file missing — re-attach the media." (no silent skip).

### 4. Lifecycle & cleanup

- The post-delete UI handler deletes each MediaItem's file before `context.delete` (SwiftData's
  `.cascade` delete rule does not run code).
- Launch-time `sweepOrphans` (after the ModelContainer loads) removes files no MediaItem
  references — the safety net for crashes/cancelled flows.

### 5. Error handling & graceful fallback

- `MediaStore.url(for:)` returns nil for missing files; UI shows the existing placeholder styling;
  publishers fail honestly per §3.
- Legacy rows (`filename == nil` after the schema change) behave exactly like missing files.
- Save failures (disk full/permissions) surface as alerts in the compose flow; publish-time
  failures map into `PublicationResult.error`.

### 6. Testing

- `MediaStoreTests`: save/url/delete/sweep/size with an injected temp directory (including
  orphan-sweep correctness and missing-file nil behavior).
- `S3SigV4Tests`: chunked file hash equals the existing in-memory hash for a fixture file.
- Publisher tests: temp-file fixtures through the existing stub-session suites
  (`StubbedNetworkSuite`); streaming upload requests asserted via `uploadTask` capture (stub
  protocol sees the same request shape; body assertions use `capturedBody()` where feasible,
  file-size headers where not).
- `PostEntryViewModelTests` migrate to filename-based construction via the test helper.
- Existing UI tests must stay green unchanged (they attach no media).

## Decisions log

1. **2026-12-06 — No migration; graceful fallback** (user decision). *Why:* pre-launch, existing
   rows are test data. *Cost if wrong:* users with real saved posts lose media — none expected.
2. **2026-12-06 — Chunked CommonCrypto hash for S3, not CryptoKit.** *Why:* CryptoKit's SHA256 is
   one-shot; streaming keeps memory bounded. *Cost if wrong:* one extra framework import.
3. **2026-12-06 — Multipart via temp file, not hand-rolled streaming bodies.** *Why:* URLSession
   has no multipart stream API; a temp file keeps RAM flat with ~20 lines. *Cost if wrong:*
   transient disk usage equal to the post size. *Correction 2026-12-06:* applies to Facebook only —
   TikTok's publisher never streams bytes (init-only JSON flow), so it needs a guard change only.
4. **2026-12-06 — Explicit delete + launch sweep rather than a custom delete hook.** *Why:*
   SwiftData gives no cascade callback; the sweep makes correctness non-dependent on UI paths.
   *Cost if wrong:* orphans can persist until next launch.
5. **2026-12-06 — `filename: String?` stored, not absolute URLs.** *Why:* portable across
   containers/restores; the root directory is resolved at access time. *Cost if wrong:* none.

## Open items / to verify at implementation

- SwiftData lightweight migration when an attribute is REMOVED (`data`) from an existing store —
  verify on a simulator that has pre-change data that the app launches and legacy rows decode with
  `filename == nil` rather than crashing.
- Facebook's multipart photo/video endpoints when the body is streamed from a file (param order /
  Content-Type expectations).
- `AVAssetImageGenerator` thumbnail generation on the test simulator for Photos-originated files.
- Whether `uploadTask(fromFile:)` + `StubURLProtocol` still delivers `capturedBody()` (it may
  deliver a stream the stub must drain — extend `capturedBody()` if needed).

## References

- `docs/ROADMAP.md` (increment ordering; App Store prep program)
- Existing code: `Models/MediaItem.swift`, `Logic/S3MediaHost.swift`, `Logic/S3SigV4.swift`,
  `Logic/Publishers/*`, `Posts/PostEntryView.swift`, `Posts/PostDetailView.swift`,
  `Posts/PostEntryViewModel.swift`, `Logic/AVFoundationVideoMetadataExtractor.swift`
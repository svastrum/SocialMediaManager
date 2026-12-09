# File-backed media storage Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Move all post media from in-memory SwiftData `Data` to files under Application Support, with publishers streaming from disk and graceful fallback for missing files.

**Architecture:** A new `MediaStore` service owns the filesystem (`Application Support/media/`, injectable root for tests); `MediaItem` gains `filename: String?` (the `data` field is removed in the final task); compose writes files at pick time; each publisher resolves filename → URL and streams via `URLSession.upload(for:fromFile:)`; cleanup = explicit delete on removal + once-per-launch orphan sweep.

**Tech Stack:** Swift 6 (strict concurrency), SwiftUI, SwiftData, URLSession uploads, CommonCrypto (incremental SHA256), AVFoundation, Swift Testing / XCTest UI tests, xcodebuild.

**Spec:** `docs/superpowers/specs/2026-12-06-file-backed-media-design.md`

**Execution order:** 1 → 2 → 3 → 4 → 5 → 6 → 7 → 7b → 8 → 9.

**Task 7b** was inserted after the Task 7 review caught a plan defect: `TelegramPublisher` reads
`imageItem.data` (missed in the original usage survey) and would break Task 8's field removal.

**Migration-window note:** Tasks 2–6 form one migration window inside a single PR. Commits between
tasks 2 and 8 leave the `data` field in place; compose-created items carry `filename` (with an
empty legacy `data`), so real-app publishing for a not-yet-converted platform would see empty
media in intermediate commits. Unit tests stay green throughout because test fixtures construct
items with real bytes. The PR merges only after Task 9's full verification. Do not cherry-pick or
merge mid-window.

## Global Constraints

- No external dependencies; Swift 6 strict concurrency; UI/publisher types `@MainActor`.
- User-facing strings via `AppStrings` / `String(localized:)`.
- Network-stubbed tests inside the serialized `StubbedNetworkSuite` (`SocialMediaManagerTests/StubbedNetworkTests.swift`).
- TDD: failing test first, watch it fail, then implement (structural-only steps excepted, noted per task).
- Test command: `xcodebuild test -scheme SocialMediaManager -destination 'platform=iOS Simulator,id=58D35A7C-9456-4C9A-94D0-EF40EDA747BB'` with `-only-testing:` filters while iterating; never two concurrent xcodebuild copies.
- Every task ends with a compiling, test-green tree (run at least the affected suites; Task 9 runs everything).
- Commit trailer: `Co-Authored-By: Claude Code <noreply@anthropic.com>`; PR body ends with `🤖 Generated with [Claude Code](https://claude.com/claude-code)`.
- Never stage the two pre-existing unstaged deletions (`.claude/settings.json`, the 2026-05-11 txt).
- User pre-approved autonomous PR merge on green tests (2026-12-06): "if tests pass feel free to merge PRs without waiting on me."

## File Structure

| File | Responsibility | Task |
|---|---|---|
| Create `SocialMediaManager/Logic/MediaStore.swift` | Filesystem service: save/url/delete/size/sweep | 1 |
| Modify `SocialMediaManager/Logic/S3SigV4.swift` | Add chunked `sha256Hex(fileURL:)` | 1 |
| Create `SocialMediaManagerTests/MediaStoreTests.swift` | Store unit tests (temp root) | 1 |
| Modify `SocialMediaManagerTests/S3SigV4Tests.swift` | File-hash equality + chunk-boundary tests | 1 |
| Modify `SocialMediaManager/Models/MediaItem.swift` | Add `filename: String?` + `init(filename:type:)` | 2 |
| Create `SocialMediaManagerTests/Utilities/MediaItemFixtures.swift` | Test helper: store + `make(data:type:)` | 2 |
| Modify `SocialMediaManager/Posts/PostEntryView.swift` | loadMediaPreview writes files; cancel discards files | 2 |
| Modify `SocialMediaManager/Posts/PostEntryViewModel.swift` | `mediaStore` property; removeMedia deletes files | 2 |
| Modify `SocialMediaManager/Logic/MediaHost.swift` | `upload(fileURL:filename:contentType:)` | 3 |
| Modify `SocialMediaManager/Logic/S3MediaHost.swift` | Streaming PUT + chunked hash | 3 |
| Modify `SocialMediaManagerTests/Utilities/FakeMediaHost.swift` | Record fileURL uploads | 3 |
| Modify `SocialMediaManager/Logic/Publishers/InstagramPublisher.swift` | Filename resolution + `mediaFileMissing` | 3 |
| Modify `SocialMediaManagerTests/StubbedNetworkTests.swift` | IG flow tests on fixtures | 3 |
| Modify `SocialMediaManager/Logic/Publishers/YouTubePublisher.swift` | Streaming resumable PUT | 4 |
| Modify `SocialMediaManagerTests/YouTubePublisherTests.swift`, `StubbedNetworkTests.swift` | YouTube fixtures + flow | 4 |
| Modify `SocialMediaManager/Logic/Publishers/TikTokPublisher.swift` | Guard switch (no byte streaming — see spec) | 5 |
| Modify `SocialMediaManager/Logic/Publishers/FacebookPublisher.swift` | Multipart temp-file streaming | 6 |
| Create `SocialMediaManagerTests/FacebookMultipartTests.swift` | Multipart builder structure tests | 6 |
| Modify `SocialMediaManager/Logic/MediaFacts.swift` | Extractor takes `URL` | 7 |
| Create `SocialMediaManager/Logic/MultipartBodyBuilder.swift` | Generalized from FacebookMultipart; shared by FB + Telegram | 7b |
| Modify `SocialMediaManager/Logic/Publishers/FacebookPublisher.swift`, `TelegramPublisher.swift` | Builder reuse; Telegram file streaming + honest-failure guard | 7b |
| Modify `SocialMediaManagerTests/MediaFactsTests.swift` | URL-based extractor tests | 7 |
| Modify `SocialMediaManager/Posts/PostDetailView.swift`, `PostHexagonView.swift`, `PostEntryView.swift`, `PostEntryViewModel.swift`, `SocialMediaPost.swift` | File-URL consumers; delete `writeToTempFile` | 7 |
| Modify `SocialMediaManager/Models/MediaItem.swift` | REMOVE `data` + `init(data:type:)` | 8 |
| Create `SocialMediaManager/Logic/MediaOrphanSweeper.swift` | Once-per-launch sweep | 8 |
| Modify `SocialMediaManager/Posts/PostsView.swift` | Call sweeper | 8 |
| Modify remaining test fixtures | Migrate any `init(data:)` sites | 8 |

---

### Task 1: MediaStore + chunked file hashing

**Files:**
- Create: `SocialMediaManager/Logic/MediaStore.swift`
- Modify: `SocialMediaManager/Logic/S3SigV4.swift`
- Create: `SocialMediaManagerTests/MediaStoreTests.swift`
- Modify: `SocialMediaManagerTests/S3SigV4Tests.swift`

**Interfaces:**
- Consumes: nothing (first task).
- Produces (Tasks 2–8 build on these):
  - `final class MediaStore: Sendable` — `static let shared`, `init(rootDirectory: URL = MediaStore.defaultRootDirectory())`, `static func defaultRootDirectory() -> URL`, `func save(data: Data, fileExtension: String) throws -> String`, `func url(for filename: String?) -> URL?`, `func delete(filename: String?)`, `func size(of filename: String?) -> Int?`, `func sweepOrphans(referencedFilenames: Set<String>)`.
  - `enum MediaStoreError: Error, LocalizedError` — `case cannotWrite(underlying: Error)`.
  - `S3SigV4.sha256Hex(fileURL: URL, chunkSize: Int = 1_048_576) throws -> String`.

- [ ] **Step 1: Write the failing tests**

Create `SocialMediaManagerTests/MediaStoreTests.swift`:

```swift
//
//  MediaStoreTests.swift
//  SocialMediaManagerTests
//
//  Created by D on 2026-12-06.
//

import Foundation
import Testing
@testable import SocialMediaManager

struct MediaStoreTests {
    private func tempStore() -> (MediaStore, URL) {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("MediaStoreTests-\(UUID().uuidString)", isDirectory: true)
        return (MediaStore(rootDirectory: root), root)
    }

    @Test func save_createsFileAndReturnsFilename() throws {
        let (store, root) = tempStore()
        let filename = try store.save(data: Data("hello".utf8), fileExtension: "jpg")
        #expect(!filename.isEmpty)
        #expect(FileManager.default.fileExists(atPath: root.appendingPathComponent(filename).path))
        #expect(try Data(contentsOf: store.url(for: filename)!) == Data("hello".utf8))
    }

    @Test func url_returnsNilForMissingAndNilFilenames() throws {
        let (store, _) = tempStore()
        #expect(store.url(for: nil) == nil)
        #expect(store.url(for: "") == nil)
        #expect(store.url(for: "does-not-exist.jpg") == nil)
    }

    @Test func delete_removesFileAndIsIdempotent() throws {
        let (store, root) = tempStore()
        let filename = try store.save(data: Data("x".utf8), fileExtension: "mov")
        store.delete(filename: filename)
        #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent(filename).path))
        store.delete(filename: filename) // idempotent
        store.delete(filename: nil)      // no-op
    }

    @Test func size_reportsFileBytes() throws {
        let (store, _) = tempStore()
        let filename = try store.save(data: Data(repeating: 0xAB, count: 1234), fileExtension: "jpg")
        #expect(store.size(of: filename) == 1234)
        #expect(store.size(of: nil) == nil)
        #expect(store.size(of: "missing.jpg") == nil)
    }

    @Test func sweepOrphans_deletesUnreferencedFilesOnly() throws {
        let (store, root) = tempStore()
        let keep = try store.save(data: Data("a".utf8), fileExtension: "jpg")
        let drop1 = try store.save(data: Data("b".utf8), fileExtension: "jpg")
        let drop2 = try store.save(data: Data("c".utf8), fileExtension: "mov")

        store.sweepOrphans(referencedFilenames: [keep])

        #expect(store.url(for: keep) != nil)
        #expect(store.url(for: drop1) == nil)
        #expect(store.url(for: drop2) == nil)
        let remaining = try FileManager.default.contentsOfDirectory(atPath: root.path)
        #expect(remaining == [keep])
    }
}
```

Append to `SocialMediaManagerTests/S3SigV4Tests.swift` (inside the existing suite):

```swift
    @Test func sha256Hex_fileURL_matchesInMemoryHash() throws {
        let payload = Data((0..<300_000).map { UInt8($0 % 251) })
        let fileURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("sigv4-filehash-\(UUID().uuidString).bin")
        try payload.write(to: fileURL)
        defer { try? FileManager.default.removeItem(at: fileURL) }

        #expect(try S3SigV4.sha256Hex(fileURL: fileURL) == S3SigV4.sha256Hex(payload))
    }

    @Test func sha256Hex_fileURL_handlesChunkBoundaries() throws {
        // 3-byte chunks over 10 bytes: exercises multi-chunk Update path.
        let payload = Data("0123456789".utf8)
        let fileURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("sigv4-chunks-\(UUID().uuidString).bin")
        try payload.write(to: fileURL)
        defer { try? FileManager.default.removeItem(at: fileURL) }

        #expect(try S3SigV4.sha256Hex(fileURL: fileURL, chunkSize: 3) == S3SigV4.sha256Hex(payload))
    }
```

- [ ] **Step 2: Run tests to verify they fail**

Run: `xcodebuild test -scheme SocialMediaManager -destination 'platform=iOS Simulator,id=58D35A7C-9456-4C9A-94D0-EF40EDA747BB' -only-testing:SocialMediaManagerTests/MediaStoreTests -only-testing:SocialMediaManagerTests/S3SigV4Tests 2>&1 | tail -20`
Expected: BUILD FAILURE — `cannot find 'MediaStore' in scope`, `sha256Hex(fileURL:...)` not found.

- [ ] **Step 3: Implement MediaStore**

Create `SocialMediaManager/Logic/MediaStore.swift`:

```swift
//
//  MediaStore.swift
//  SocialMediaManager
//
//  Created by D on 2026-12-06.
//
//  Filesystem home for post media. SwiftData stores only filenames; this is
//  the single component that touches the media directory.
//

import Foundation

enum MediaStoreError: Error, LocalizedError {
    case cannotWrite(underlying: Error)

    var errorDescription: String? {
        switch self {
        case .cannotWrite(let error): return "Could not write media file: \(error.localizedDescription)"
        }
    }
}

final class MediaStore: Sendable {
    static let shared = MediaStore()

    let rootDirectory: URL

    init(rootDirectory: URL = MediaStore.defaultRootDirectory()) {
        self.rootDirectory = rootDirectory
    }

    static func defaultRootDirectory() -> URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let directory = appSupport.appendingPathComponent("media", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    /// Writes `data` as `<UUID>.<fileExtension>`; returns the filename.
    func save(data: Data, fileExtension: String) throws -> String {
        let filename = "\(UUID().uuidString).\(fileExtension)"
        let url = rootDirectory.appendingPathComponent(filename)
        do {
            try data.write(to: url, options: .atomic)
            return filename
        } catch {
            throw MediaStoreError.cannotWrite(underlying: error)
        }
    }

    /// Resolves a stored filename; nil for nil/empty/missing files.
    func url(for filename: String?) -> URL? {
        guard let filename, !filename.isEmpty else { return nil }
        let url = rootDirectory.appendingPathComponent(filename)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    func delete(filename: String?) {
        guard let filename, !filename.isEmpty else { return }
        try? FileManager.default.removeItem(at: rootDirectory.appendingPathComponent(filename))
    }

    func size(of filename: String?) -> Int? {
        guard let url = url(for: filename),
              let attributes = try? FileManager.default.attributesOfItem(atPath: url.path),
              let bytes = attributes[.size] as? Int else { return nil }
        return bytes
    }

    /// Deletes files in the root that no MediaItem references. Best-effort.
    func sweepOrphans(referencedFilenames: Set<String>) {
        guard let contents = try? FileManager.default.contentsOfDirectory(
            at: rootDirectory, includingPropertiesForKeys: nil) else { return }
        for url in contents where !referencedFilenames.contains(url.lastPathComponent) {
            try? FileManager.default.removeItem(at: url)
        }
    }
}
```

- [ ] **Step 4: Implement the chunked file hash**

In `SocialMediaManager/Logic/S3SigV4.swift`, add `import CommonCrypto` and (inside the enum, next to the existing `sha256Hex(Data)`):

```swift
    /// Streaming SHA256 over a file in fixed-size chunks — bounded memory, unlike
    /// the one-shot CryptoKit hash. CommonCrypto's incremental API is used because
    /// CryptoKit offers no Update/Final stepping.
    static func sha256Hex(fileURL: URL, chunkSize: Int = 1_048_576) throws -> String {
        guard let handle = try? FileHandle(forReadingFrom: fileURL) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        defer { try? handle.close() }

        var context = CC_SHA256_CTX()
        CC_SHA256_Init(&context)
        while true {
            let chunk = handle.readData(ofLength: chunkSize)
            if chunk.isEmpty { break }
            chunk.withUnsafeBytes { raw in
                guard let base = raw.bindMemory(to: UInt8.self).baseAddress else { return }
                CC_SHA256_Update(&context, base, CC_LONG(chunk.count))
            }
        }
        var digest = [UInt8](repeating: 0, count: Int(CC_SHA256_DIGEST_LENGTH))
        CC_SHA256_Final(&digest, &context)
        return digest.map { String(format: "%02x", $0) }.joined()
    }
```

(If `CC_SHA256_CTX` needs `var context = CC_SHA256_CTX()` spelled differently on this SDK, follow the existing `sha256Hex(Data)` import style in the file; the API is stable CommonCrypto.)

- [ ] **Step 5: Run tests to verify they pass**

Run: the Step 2 command. Expected: MediaStoreTests 5/5 + S3SigV4Tests (existing + 2 new) all PASS.

- [ ] **Step 6: Commit**

```bash
git add SocialMediaManager/Logic/MediaStore.swift SocialMediaManager/Logic/S3SigV4.swift SocialMediaManagerTests/MediaStoreTests.swift SocialMediaManagerTests/S3SigV4Tests.swift
git commit -m "Add MediaStore file service and chunked SHA256 file hashing

Co-Authored-By: Claude Code <noreply@anthropic.com>"
```

---

### Task 2: MediaItem.filename + compose flow writes files

**Files:**
- Modify: `SocialMediaManager/Models/MediaItem.swift`
- Create: `SocialMediaManagerTests/Utilities/MediaItemFixtures.swift`
- Modify: `SocialMediaManager/Posts/PostEntryView.swift` (loadMediaPreview ~lines 221–247; cancel paths)
- Modify: `SocialMediaManager/Posts/PostEntryViewModel.swift` (mediaStore property ~line 17; removeMedia ~line 84)

**Interfaces:**
- Consumes: Task 1's `MediaStore` (`save`, `url`, `delete`).
- Produces (Tasks 3–8 build on these):
  - `MediaItem.filename: String?` and `init(filename: String?, type: MediaType)`.
  - `MediaItemFixtures.store: MediaStore` and `MediaItemFixtures.make(data: Data, type: MediaItem.MediaType) throws -> MediaItem` (test helper).
  - `PostEntryViewModel.mediaStore: MediaStore` (default `.shared`).

Note: the legacy `data` field and `init(data:type:)` STAY in this task (removal is Task 8). The
new init sets `data = Data()` — an explicitly temporary state; no production consumer may read
`.data` on compose-created items after this task (publishers convert in Tasks 3–6; UI converts in
Task 7; intermediate real-app gaps are covered by the migration-window note).

- [ ] **Step 1: Add the model field and test fixtures**

In `SocialMediaManager/Models/MediaItem.swift`, add below `var data: Data`:

```swift
    /// File-backed storage (Application Support/media). `nil` = missing or legacy media.
    /// `data` is the legacy inline field, removed once all consumers convert.
    var filename: String?
```

and add the new initializer next to `init(data:type:)`:

```swift
    init(filename: String?, type: MediaType) {
        self.filename = filename
        self.type = type
        self.timestamp = Date()
        self.data = Data() // legacy field; producers must set `filename` instead
    }
```

Create `SocialMediaManagerTests/Utilities/MediaItemFixtures.swift`:

```swift
//
//  MediaItemFixtures.swift
//  SocialMediaManagerTests
//
//  Created by D on 2026-12-06.
//

import Foundation
@testable import SocialMediaManager

/// Shared fixture store + builder for file-backed MediaItems in tests.
enum MediaItemFixtures {
    static let store = MediaStore(
        rootDirectory: FileManager.default.temporaryDirectory
            .appendingPathComponent("MediaFixtures-\(ProcessInfo.processInfo.processIdentifier)", isDirectory: true))

    /// Saves `data` through the fixture store and returns a file-backed MediaItem.
    static func make(data: Data, type: MediaItem.MediaType) throws -> MediaItem {
        let ext = type == .image ? "jpg" : "mov"
        let filename = try store.save(data: data, fileExtension: ext)
        return MediaItem(filename: filename, type: type)
    }
}
```

- [ ] **Step 2: Migrate the compose flow (loadMediaPreview)**

In `SocialMediaManager/Posts/PostEntryView.swift`, replace the body of
`loadMediaPreview(from:)` (the `MediaPickerSection` private view) with:

```swift
    private func loadMediaPreview(from mediaItems: [PhotosPickerItem]) async {
        // Drop files from the previous selection before replacing the list.
        for previous in previewMediaItems {
            viewModel.mediaStore.delete(filename: previous.filename)
        }
        previewMediaItems = []
        let extractor = AVFoundationVideoMetadataExtractor()
        for item in mediaItems {
            do {
                guard let data = try await item.loadTransferable(type: Data.self) else {
                    _postEntryLogger.error("PhotosPicker returned no transferable data; skipping item")
                    continue
                }
                let isImage = item.supportedContentTypes.contains(where: { $0.conforms(to: .image) })
                let filename = try viewModel.mediaStore.save(
                    data: data, fileExtension: isImage ? "jpg" : "mov")
                if isImage {
                    previewMediaItems.append(MediaItem(filename: filename, type: .image))
                } else {
                    let mediaItem = MediaItem(filename: filename, type: .video)
                    if let url = viewModel.mediaStore.url(for: filename),
                       let facts = await extractor.extract(from: data) {
                        mediaItem.videoDurationSeconds = facts.durationSeconds
                        mediaItem.videoWidth = facts.width
                        mediaItem.videoHeight = facts.height
                    }
                    previewMediaItems.append(mediaItem)
                }
            } catch {
                _postEntryLogger.error("Failed to load media: \(error.localizedDescription, privacy: .public)")
            }
        }
    }
```

(The extractor still takes `Data` here — it converts to URL in Task 7. The old
`loadThumbnail()` fallback path is removed: a video whose data cannot be loaded is skipped with
a log instead of being represented by a thumbnail-only item, which would have published a
thumbnail as the video.)

**Save-failure surfacing (spec §5):** a MediaStore `save` failure (disk full/permissions) must
alert, not just log. In `PostEntryViewModel`, add:

```swift
    var mediaLoadErrorMessage: String?
```

In `loadMediaPreview`'s catch block, set
`viewModel.mediaLoadErrorMessage = "Could not attach media: \(error.localizedDescription)"`
(wrap with `String(localized:)` per AppStrings convention — add
`AppStrings.PostEntry.mediaLoadFailed` = `String(localized: "Could not attach media")` and format
the underlying error into the alert message). In `PostEntryView.body`, add an alert next to the
existing ones:

```swift
         .alert(AppStrings.PostEntry.mediaLoadFailed, isPresented: Binding(
            get: { viewModel.mediaLoadErrorMessage != nil },
            set: { if !$0 { viewModel.mediaLoadErrorMessage = nil } }
         )) {
            Button("OK", role: .cancel) { }
         } message: {
            Text(viewModel.mediaLoadErrorMessage ?? "")
         }
```

In `PostEntryViewModel.swift`, add the store property near `previewMediaItems` (line ~17):

```swift
    var mediaStore: MediaStore = .shared
```

and replace `removeMedia(at:)` with:

```swift
    func removeMedia(at offsets: IndexSet) {
        for index in offsets.reversed() {
            mediaStore.delete(filename: previewMediaItems[index].filename)
            previewMediaItems.remove(at: index)
            selectedMedia.remove(at: index)
        }
    }
```

- [ ] **Step 3: Discard preview files on cancel**

In `PostEntryView.swift`, add:

```swift
    private func discardPreviewMedia() {
        for item in viewModel.previewMediaItems {
            viewModel.mediaStore.delete(filename: item.filename)
        }
    }
```

Call `discardPreviewMedia()` in EVERY dismiss-without-save path: the plain `handleCancel()`
else-branch, and the confirmation dialog's destructive branch (find the dialog bound to
`viewModel.isShowingCancelConfirmation` / `isShowingCancelConfirm` in this file and wire its
confirm action). On the save paths (success or error alert) files must NOT be deleted — the post
owns them.

- [ ] **Step 4: Verify build + affected suites**

Run: `-only-testing:SocialMediaManagerTests/PostEntryViewModelTests` and a full
`-only-testing:SocialMediaManagerTests` regression.
Expected: all green — existing VM tests still use `init(data:)` (unchanged this task); they get
migrated in Tasks 7–8 where their consumers convert.

- [ ] **Step 5: Commit**

```bash
git add SocialMediaManager/Models/MediaItem.swift SocialMediaManagerTests/Utilities/MediaItemFixtures.swift SocialMediaManager/Posts/PostEntryView.swift SocialMediaManager/Posts/PostEntryViewModel.swift
git commit -m "Write picked media to MediaStore files; filename on MediaItem

Co-Authored-By: Claude Code <noreply@anthropic.com>"
```

---

### Task 3: File-based MediaHost + S3 streaming + Instagram

**Files:**
- Modify: `SocialMediaManager/Logic/MediaHost.swift`
- Modify: `SocialMediaManager/Logic/S3MediaHost.swift`
- Modify: `SocialMediaManagerTests/Utilities/FakeMediaHost.swift`
- Modify: `SocialMediaManager/Logic/Publishers/InstagramPublisher.swift`
- Modify: `SocialMediaManagerTests/StubbedNetworkTests.swift` (InstagramPublisherTests nested suite)

**Interfaces:**
- Consumes: Task 1 (`MediaStore.url`, `S3SigV4.sha256Hex(fileURL:)`), Task 2 (`MediaItem.filename`, `MediaItemFixtures`).
- Produces (Tasks 4–8 build on these):
  - `protocol MediaHost { func upload(fileURL: URL, filename: String, contentType: String) async throws -> URL; func delete(publicURL: URL) async }` (the `Data` variant is REPLACED, not kept).
  - `YouTubeError`-style new case on `InstagramError`: `mediaFileMissing` → "Media file missing — re-attach the media."
  - `InstagramPublisher.init(hostProvider:session:mediaStore:)` with `mediaStore: MediaStore = .shared`.

- [ ] **Step 1: Update the protocol, fake, and host; migrate IG tests (RED)**

`SocialMediaManager/Logic/MediaHost.swift` — replace the protocol body:

```swift
protocol MediaHost: Sendable {
    func upload(fileURL: URL, filename: String, contentType: String) async throws -> URL
    func delete(publicURL: URL) async
}
```

`SocialMediaManagerTests/Utilities/FakeMediaHost.swift` — replace with:

```swift
final class FakeMediaHost: MediaHost, @unchecked Sendable {
    private(set) var uploads: [(fileURL: URL, filename: String, contentType: String)] = []
    private(set) var deletes: [URL] = []
    var uploadFails = false

    func upload(fileURL: URL, filename: String, contentType: String) async throws -> URL {
        if uploadFails { throw S3HostError.uploadFailed(status: -1) }
        uploads.append((fileURL, filename, contentType))
        return URL(string: "https://fake.host/\(uploads.count)/\(filename)")!
    }

    func delete(publicURL: URL) async { deletes.append(publicURL) }
}
```

In `StubbedNetworkTests.swift`'s `InstagramPublisherTests` nested suite:
- Replace every `MediaItem(data: ..., type: ...)` construction with
  `try MediaItemFixtures.make(data: ..., type: ...)` (test methods become `throws` — they already are).
- Construct the publisher with the fixture store:
  `InstagramPublisher(hostProvider: { _ in host }, session: stubSession(), mediaStore: MediaItemFixtures.store)`.
- Update upload assertions from `host.uploads` data tuples to fileURL tuples, e.g. the happy path's
  `#expect(host.uploads.count == 1)` stays; where a test asserted uploaded bytes, assert
  `try Data(contentsOf: host.uploads[0].fileURL)` equals the fixture bytes.
- Add one new test: `publish_failsWhenMediaFileMissing` — build a post whose item has
  `filename = nil` (`MediaItem(filename: nil, type: .video)`), publish with valid hosting config →
  `result.status == .failed` and `result.error` contains "missing".

Run: `-only-testing:SocialMediaManagerTests/StubbedNetworkSuite/InstagramPublisherTests`
Expected: BUILD FAILURE (protocol mismatch) — that is the RED.

- [ ] **Step 2: Stream in S3MediaHost**

Replace `S3MediaHost.upload` with:

```swift
    func upload(fileURL: URL, filename: String, contentType: String) async throws -> URL {
        let key = "\(UUID().uuidString)-\(filename)"
        guard let objectURL = config.objectURL(for: key) else { throw S3HostError.invalidConfig }
        let payloadHash = try S3SigV4.sha256Hex(fileURL: fileURL)
        var request = URLRequest(url: objectURL)
        request.httpMethod = "PUT"
        request.setValue(contentType, forHTTPHeaderField: "Content-Type")
        let parameters = S3SigV4.Parameters(
            accessKeyID: config.accessKeyID,
            secretAccessKey: config.secretAccessKey,
            region: config.region)
        for (field, value) in S3SigV4.authorization(
            method: "PUT", url: objectURL,
            payloadHash: payloadHash,
            parameters: parameters, date: Date()) {
            request.setValue(value, forHTTPHeaderField: field)
        }
        let (_, response) = try await session.upload(for: request, fromFile: fileURL)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            throw S3HostError.uploadFailed(status: (response as? HTTPURLResponse)?.statusCode ?? -1)
        }
        guard let publicURL = config.publicURL(for: key) else { throw S3HostError.invalidConfig }
        return publicURL
    }
```

(`delete` is unchanged.)

- [ ] **Step 3: Convert InstagramPublisher**

In `SocialMediaManager/Logic/Publishers/InstagramPublisher.swift`:
1. Add the error case to `InstagramError`: `case mediaFileMissing` with
   `errorDescription` = "Media file missing — re-attach the media." (match the file's existing
   switch/error style).
2. Add a stored property + init parameter:
   `private let mediaStore: MediaStore`, init signature becomes
   `init(hostProvider: @escaping (InstagramHostingConfig) -> MediaHost = { S3MediaHost(config: $0) }, session: URLSession = .shared, mediaStore: MediaStore = .shared)`.
3. Replace the media guards + upload call (currently ~lines 83–93):

```swift
        guard let item = post.mediaItems.first else { return failed(.noMedia) }
        guard post.mediaItems.count == 1 else { return failed(.multipleMediaItems) }
        guard let fileURL = mediaStore.url(for: item.filename) else {
            return failed(.mediaFileMissing)
        }

        let host = hostProvider(config)
        let publicURL: URL
        do {
            publicURL = try await host.upload(
                fileURL: fileURL, filename: "instagram-post",
                contentType: item.type == .video ? "video/mp4" : "image/jpeg")
        } catch {
            return PublicationResult(platform: .instagram, post: post, status: .failed,
                                     error: error.localizedDescription)
        }
```

- [ ] **Step 4: Run tests to verify they pass**

Run: `-only-testing:SocialMediaManagerTests/StubbedNetworkSuite` — expect the IG suite (now 5 tests)
plus S3/Google/YouTube-flow suites all green. NOTE: `S3MediaHostTests` (nested suite) still calls
the OLD `upload(data:...)` — update it in this same task: its upload test builds a fixture file via
`MediaItemFixtures.store.save(...)` (or a local temp store) and calls
`host.upload(fileURL:filename:contentType:)`; assertions unchanged except the body assertion uses
`request.capturedBody()` if the stub delivers file-upload bodies, otherwise assert the
Authorization/Content-Type headers and skip the body equality (record which in the report — the
spec's open item covers this).

- [ ] **Step 5: Commit**

```bash
git add SocialMediaManager/Logic/MediaHost.swift SocialMediaManager/Logic/S3MediaHost.swift SocialMediaManagerTests/Utilities/FakeMediaHost.swift SocialMediaManager/Logic/Publishers/InstagramPublisher.swift SocialMediaManagerTests/StubbedNetworkTests.swift
git commit -m "Stream Instagram media uploads from MediaStore files via SigV4

Co-Authored-By: Claude Code <noreply@anthropic.com>"
```

---

### Task 4: YouTube streaming resumable upload

**Files:**
- Modify: `SocialMediaManager/Logic/Publishers/YouTubePublisher.swift`
- Modify: `SocialMediaManagerTests/YouTubePublisherTests.swift`
- Modify: `SocialMediaManagerTests/StubbedNetworkTests.swift` (YouTubePublisherFlowTests nested suite)

**Interfaces:**
- Consumes: Task 2 (`MediaItem.filename`, `MediaItemFixtures`), Task 1 (`MediaStore`).
- Produces: `YouTubeError.mediaFileMissing` case; `YouTubePublisher.init(session:mediaStore:)` with `mediaStore: MediaStore = .shared`; `uploadOnce(post:fileURL:credential:)` internal shape.

- [ ] **Step 1: Migrate YouTube tests to fixtures (RED where behavior changes)**

In `YouTubePublisherTests.swift` and the `YouTubePublisherFlowTests` suite in
`StubbedNetworkTests.swift`: replace `MediaItem(data: ..., type: .video)` constructions with
`try MediaItemFixtures.make(data: ..., type: .video)`; construct publishers with
`YouTubePublisher(session: stubSession(), mediaStore: MediaItemFixtures.store)`. Add one guard
test: an item with `filename: nil` publishes as `.failed` with an error containing "missing".

Run: `-only-testing:SocialMediaManagerTests/YouTubePublisherTests` — existing tests still pass
(they exercise `.data` which still exists); the new missing-file test FAILS (RED: current code
checks `!videoItem.data.isEmpty` and fixture items carry empty legacy data — wait, fixture items
now have `data == Data()`, so even the happy-path fixture tests would fail on the old guard. That
is expected: this task converts the publisher; RED shows the guard mismatch, GREEN follows.)

- [ ] **Step 2: Convert the publisher**

In `YouTubePublisher.swift`:
1. Add `case mediaFileMissing` to `YouTubeError` → "Media file missing — re-attach the video."
2. Add `private let mediaStore: MediaStore`; extend the EXISTING init — which already defaults
   `session` to the 900s `uploadSession` (do NOT change that default back to `.shared`) — by
   appending `mediaStore: MediaStore = .shared`.
3. In `publish`: replace the video guard and upload call:

```swift
        guard let videoItem = post.mediaItems.first(where: { $0.type == .video }) else {
            let error: YouTubeError = post.mediaItems.contains(where: { $0.type == .image })
                ? .imageNotSupported : .textNotSupported
            return failedResult(post: post, error: error)
        }
        guard let fileURL = mediaStore.url(for: videoItem.filename) else {
            return failedResult(post: post, error: .mediaFileMissing)
        }
```

and thread `fileURL` through `uploadWithOneRetry(post:data:...)` → `uploadWithOneRetry(post:fileURL:...)`
and `uploadOnce(post:data:...)` → `uploadOnce(post:fileURL:...)`:
   - Replace `data.count` usage for `X-Upload-Content-Length` with the file size:
     `let contentLength = (try? FileManager.default.attributesOfItem(atPath: fileURL.path)[.size] as? Int) ?? 0`.
   - Replace the PUT step:

```swift
        var putRequest = URLRequest(url: uploadURL)
        putRequest.httpMethod = "PUT"
        putRequest.setValue("video/mp4", forHTTPHeaderField: "Content-Type")
        let (putData, putResponse) = try await session.upload(for: putRequest, fromFile: fileURL)
```

   - The 401-retry path re-runs `uploadOnce` with the same `fileURL` (no behavioral change).

- [ ] **Step 3: Run tests to verify they pass**

Run: `-only-testing:SocialMediaManagerTests/YouTubePublisherTests` and
`-only-testing:SocialMediaManagerTests/StubbedNetworkSuite/YouTubePublisherFlowTests` — all green.
If the stub cannot deliver file-upload bodies to `capturedBody()`, adjust body assertions to
headers + the `part=status` flow only, and record the deviation (spec open item).

- [ ] **Step 4: Commit**

```bash
git add SocialMediaManager/Logic/Publishers/YouTubePublisher.swift SocialMediaManagerTests/YouTubePublisherTests.swift SocialMediaManagerTests/StubbedNetworkTests.swift
git commit -m "Stream YouTube resumable uploads from MediaStore files

Co-Authored-By: Claude Code <noreply@anthropic.com>"
```
---

### Task 5: TikTok guard switch (no byte streaming)

**Files:**
- Modify: `SocialMediaManager/Logic/Publishers/TikTokPublisher.swift`

**Interfaces:**
- Consumes: Task 2 (`MediaItem.filename`), Task 1 (`MediaStore.size`).
- Produces: `TikTokPublisher.init(mediaStore:)` with `mediaStore: MediaStore = .shared`; `publishVideo`/`publishImage` lose their unused `videoData:`/`imageData:` parameters.

Per the spec (corrected 2026-12-06): TikTok's publisher posts JSON init requests and never uploads
media bytes — the `videoData`/`imageData` parameters exist solely for the `isEmpty` guard. This
task switches the guards to file checks and drops the dead parameters. No TikTok publish flow tests
exist today; this task verifies compilation + the existing suite.

- [ ] **Step 1: Convert the guards**

Add the store property (the class has no explicit init today — add one):

```swift
    private let mediaStore: MediaStore

    init(mediaStore: MediaStore = .shared) {
        self.mediaStore = mediaStore
    }
```

In `publish(post:credentials:)`, replace the media branches:

```swift
        if let videoItem = post.mediaItems.first(where: { $0.type == .video }),
           let size = mediaStore.size(of: videoItem.filename), size > 0 {
            let contentId = try await publishVideo(
                clientKey: clientKey, clientSecret: clientSecret,
                accessToken: accessToken, title: post.title, post: post)
            // ... existing pollForCompletion block unchanged ...
        } else if let imageItem = post.mediaItems.first(where: { $0.type == .image }),
                  let size = mediaStore.size(of: imageItem.filename), size > 0 {
            let contentId = try await publishImage(
                clientKey: clientKey, clientSecret: clientSecret,
                accessToken: accessToken, caption: post.content, post: post)
            // ... existing return unchanged ...
        } else {
            // ... existing text-only failure unchanged ...
        }
```

and update the two private method signatures to drop `videoData: Data` / `imageData: Data`
(their bodies never use them — verify with a read before deleting).

- [ ] **Step 2: Verify**

Run: `-only-testing:SocialMediaManagerTests` full unit surface. Expected: green (no TikTok publish
tests exist; `TikTokVisibilityTests` unaffected).

- [ ] **Step 3: Commit**

```bash
git add SocialMediaManager/Logic/Publishers/TikTokPublisher.swift
git commit -m "Switch TikTok media guards to file-backed checks

Co-Authored-By: Claude Code <noreply@anthropic.com>"
```

---

### Task 6: Facebook multipart temp-file streaming

**Files:**
- Modify: `SocialMediaManager/Logic/Publishers/FacebookPublisher.swift`
- Create: `SocialMediaManagerTests/FacebookMultipartTests.swift`

**Interfaces:**
- Consumes: Task 2 (`MediaItem.filename`, `MediaItemFixtures`), Task 1 (`MediaStore`).
- Produces: file-scope `enum FacebookMultipart` with
  `static func build(textParts: [(name: String, value: String)], filePartName: String, filePartFilename: String, fileContentType: String, sourceURL: URL, boundary: String = ...) throws -> (url: URL, contentType: String)`;
  `publishPhoto(pageId:accessToken:fileURL:caption:)` and `publishVideo(pageId:accessToken:fileURL:description:)`; `FacebookPublisher.init(mediaStore:)`.

- [ ] **Step 1: Write the failing builder tests**

Create `SocialMediaManagerTests/FacebookMultipartTests.swift`:

```swift
//
//  FacebookMultipartTests.swift
//  SocialMediaManagerTests
//
//  Created by D on 2026-12-06.
//

import Foundation
import Testing
@testable import SocialMediaManager

struct FacebookMultipartTests {
    @Test func build_assemblesTextPartFilePartAndClosingBoundary() throws {
        let source = FileManager.default.temporaryDirectory
            .appendingPathComponent("fb-source-\(UUID().uuidString).jpg")
        let bytes = Data(repeating: 0x42, count: 5000)
        try bytes.write(to: source)
        defer { try? FileManager.default.removeItem(at: source) }

        let (multipartURL, contentType) = try FacebookMultipart.build(
            textParts: [("caption", "hello world")],
            filePartName: "source",
            filePartFilename: "photo.jpg",
            fileContentType: "image/jpeg",
            sourceURL: source,
            boundary: "Boundary-TEST")
        defer { try? FileManager.default.removeItem(at: multipartURL) }

        #expect(contentType == "multipart/form-data; boundary=Boundary-TEST")

        // Exact expected composition: caption part, file part header, raw bytes, closing boundary.
        let expected = Data([
            "--Boundary-TEST\r\n",
            "Content-Disposition: form-data; name=\"caption\"\r\n\r\n",
            "hello world\r\n",
            "--Boundary-TEST\r\n",
            "Content-Disposition: form-data; name=\"source\"; filename=\"photo.jpg\"\r\n",
            "Content-Type: image/jpeg\r\n\r\n",
        ].joined().utf8) + bytes
            + Data("\r\n--Boundary-TEST--\r\n".utf8)

        #expect(try Data(contentsOf: multipartURL) == expected)
    }
}
```

The test proves part order, headers, file bytes verbatim, and the closing boundary by exact
equality against the expected composition.

- [ ] **Step 2: Run tests to verify they fail**

Run: `-only-testing:SocialMediaManagerTests/FacebookMultipartTests`
Expected: BUILD FAILURE — `cannot find 'FacebookMultipart' in scope`.

- [ ] **Step 3: Implement the builder and convert Facebook**

In `FacebookPublisher.swift`, add at file scope:

```swift
/// Assembles a multipart/form-data body into a temp file so large media never sits in RAM:
/// text parts first, then one file part whose bytes are copied from `sourceURL` in chunks,
/// then the closing boundary. The caller owns and must delete the returned temp file.
enum FacebookMultipart {
    static func build(
        textParts: [(name: String, value: String)],
        filePartName: String,
        filePartFilename: String,
        fileContentType: String,
        sourceURL: URL,
        boundary: String = "Boundary-\(UUID().uuidString)"
    ) throws -> (url: URL, contentType: String) {
        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        try Data().write(to: tempURL)
        let handle = try FileHandle(forWritingTo: tempURL)
        defer { try? handle.close() }

        func write(_ string: String) throws {
            try handle.write(contentsOf: Data(string.utf8))
        }

        for part in textParts {
            try write("--\(boundary)\r\n")
            try write("Content-Disposition: form-data; name=\"\(part.name)\"\r\n\r\n")
            try write("\(part.value)\r\n")
        }
        try write("--\(boundary)\r\n")
        try write("Content-Disposition: form-data; name=\"\(filePartName)\"; filename=\"\(filePartFilename)\"\r\n")
        try write("Content-Type: \(fileContentType)\r\n\r\n")

        let source = try FileHandle(forReadingFrom: sourceURL)
        defer { try? source.close() }
        while true {
            let chunk = try source.read(upToCount: 1_048_576) ?? Data()
            if chunk.isEmpty { break }
            try handle.write(contentsOf: chunk)
        }
        try write("\r\n--\(boundary)--\r\n")
        return (tempURL, "multipart/form-data; boundary=\(boundary)")
    }
}
```

Then convert the publisher (read the current `publishPhoto`/`publishVideo` bodies first; the
multipart structure and headers shown below must match what they build today, byte-for-byte in the
part ordering):

1. Add the store property + init:

```swift
    private let mediaStore: MediaStore

    init(mediaStore: MediaStore = .shared) {
        self.mediaStore = mediaStore
    }
```

2. In `publish`, replace the media guards with file checks
   (`mediaStore.size(of:) > 0`, mirroring Task 5's pattern) and resolve
   `guard let fileURL = mediaStore.url(for: item.filename) else { ... }` — on missing file return
   the existing failure style with "Media file missing — re-attach the media." (add a
   `FacebookError.mediaFileMissing` case if the error enum is extensible; otherwise reuse the
   closest existing case and record the choice).
3. `publishPhoto(pageId:accessToken:fileURL:caption:)`: build via
   `FacebookMultipart.build(textParts: [("caption", caption)], filePartName: "source", filePartFilename: "photo.jpg", fileContentType: "image/jpeg", sourceURL: fileURL)`,
   set the returned contentType, keep the existing `access_token` header, then
   `let (data, response) = try await URLSession.shared.upload(for: request, fromFile: multipart.url)`
   with `defer { try? FileManager.default.removeItem(at: multipart.url) }`. Response parsing unchanged.
4. `publishVideo(pageId:accessToken:fileURL:description:)`: same pattern with
   textParts `[("description", description)]`, file part `("file", "video.mp4", "video/mp4")`,
   preserving the existing `upload_index: 0` / `upload_session_id: final` headers and response parsing.

- [ ] **Step 4: Run tests to verify they pass**

Run: `-only-testing:SocialMediaManagerTests/FacebookMultipartTests` then
`-only-testing:SocialMediaManagerTests`. Expected: green.

- [ ] **Step 5: Commit**

```bash
git add SocialMediaManager/Logic/Publishers/FacebookPublisher.swift SocialMediaManagerTests/FacebookMultipartTests.swift
git commit -m "Stream Facebook multipart uploads from temp files

Co-Authored-By: Claude Code <noreply@anthropic.com>"
```

---

### Task 7: UI consumers + URL-based extractor

**Files:**
- Modify: `SocialMediaManager/Logic/MediaFacts.swift` (protocol + implementation)
- Modify: `SocialMediaManagerTests/MediaFactsTests.swift`
- Modify: `SocialMediaManager/Posts/PostEntryView.swift` (extractor call, PlatformMediaView, VideoOverlay usage)
- Modify: `SocialMediaManager/Posts/PostDetailView.swift` (direct file URLs; delete `writeToTempFile`)
- Modify: `SocialMediaManager/Models/SocialMediaPost.swift` (remove `image` property)
- Modify: `SocialMediaManager/Posts/PostHexagonView.swift` (`showImage`)
- Modify: `SocialMediaManager/Posts/PostEntryViewModel.swift` (`mediaIssues` byte totals)

**Interfaces:**
- Consumes: Tasks 1–2 (`MediaStore`, `filename`), all publisher tasks (no `.data` reads remain in Logic).
- Produces: `VideoMetadataExtracting.extract(from url: URL) async -> MediaFacts?`; `PostEntryViewModel.mediaIssues(for:)` sizes via `mediaStore`; no public `SocialMediaPost.image`.

- [ ] **Step 1: Convert the extractor (RED via MediaFactsTests)**

In `MediaFactsTests.swift`, switch the three tests to URL inputs: the two fixture tests pass the
fixture file URL directly (the existing `fixtureData(...)` helper writes bundle fixtures to temp —
reuse its URL, or load to Data once and write to a temp file in the test), and the "not video"
test writes `Data("not video".utf8)` to a temp file and passes its URL. Update the protocol and
implementation in `MediaFacts.swift`:

```swift
protocol VideoMetadataExtracting: Sendable {
    func extract(from url: URL) async -> MediaFacts?
}

/// Extracts facts directly from a media file — no temp-file round trip.
struct AVFoundationVideoMetadataExtractor: VideoMetadataExtracting {
    func extract(from url: URL) async -> MediaFacts? {
        let asset = AVURLAsset(url: url)
        do {
            let duration = try await asset.load(.duration)
            guard duration.seconds > 0,
                  let track = try await asset.loadTracks(withMediaType: .video).first else {
                return nil
            }
            let size = try await track.load(.naturalSize)
                .applying(try await track.load(.preferredTransform))
            return MediaFacts(
                durationSeconds: duration.seconds,
                width: Int(abs(size.width)),
                height: Int(abs(size.height))
            )
        } catch {
            return nil
        }
    }
}
```

Run: `-only-testing:SocialMediaManagerTests/MediaFactsTests` — expected RED is the build failure
from the PostEntryView call site still passing Data; update that call in Step 3 before GREEN.

- [ ] **Step 2: Migrate PostEntryViewModelTests to fixtures**

In `PostEntryViewModelTests.swift`, replace all `MediaItem(data: ..., type: ...)` constructions with
`try MediaItemFixtures.make(data: ..., type: ...)` (test methods become `throws`). The
`characterCount`/`canPost` tests that never inspect media are unaffected semantically.

- [ ] **Step 3: Convert the views and VM**

`PostEntryView.swift`:
- In `loadMediaPreview` (Task 2's version), change the extractor call to use the stored file:
  `if let url = viewModel.mediaStore.url(for: filename), let facts = await extractor.extract(from: url) { ... }`.
- Replace `PlatformMediaView`'s data reads with URL-driven async loading. Give the view the
  resolved URL and use:

```swift
private struct PlatformMediaView: View {
    var mediaItem: MediaItem
    var mediaURL: URL?

    var body: some View {
        if mediaItem.type == .image {
            StoredMediaImage(url: mediaURL)
        } else if mediaItem.type == .video {
            VideoThumbnailView(url: mediaURL, playIcon: Image(systemName: "play.circle.fill"))
        }
    }
}

private struct StoredMediaImage: View {
    var url: URL?
    @State private var image: UIImage?

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image).resizable().scaledToFit()
            } else {
                Image(systemName: "photo.badge.exclamationmark")
                    .resizable().scaledToFit()
            }
        }
        .task(id: url) {
            image = url.flatMap { UIImage(contentsOfFile: $0.path) }
        }
    }
}

private struct VideoThumbnailView: View {
    var url: URL?
    var playIcon: Image
    @State private var thumbnail: UIImage?

    var body: some View {
        ZStack {
            if let thumbnail {
                Image(uiImage: thumbnail).resizable().scaledToFit()
            }
            playIcon
        }
        .task(id: url) {
            guard let url else { return }
            let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
            generator.appliesPreferredTrackTransform = true
            generator.maximumSize = CGSize(width: 400, height: 400)
            if let cgImage = try? await generator.image(at: .zero).image {
                thumbnail = UIImage(cgImage: cgImage)
            }
        }
    }
}
```

Update the `MediaScrollView` call site to pass `mediaURL: viewModel.mediaStore.url(for: mediaItem.filename)`
(thread the view model's store into `MediaScrollView`/`PlatformMediaView` via a parameter). Delete
the old `VideoOverlay` struct and the `PhotosPickerItem.loadThumbnail()` extension ONLY if the
final grep shows no other callers; otherwise leave them.

`PostDetailView.swift`: replace the `createdTempURL`/`loadedTempURL` machinery and
`groupedContent`'s data reads with:

```swift
    private var mediaURL: URL? {
        MediaStore.shared.url(for: mediaItem.filename)
    }
```

Image branch: `if let url = mediaURL, let uiImage = UIImage(contentsOfFile: url.path) { Image(uiImage: uiImage)... } else { existing placeholder }`.
Video branch: `if let url = mediaURL { VideoPlayer(player: AVPlayer(url: url)).frame(maxHeight: 200) } else { existing placeholder }`.
Delete the `.task(id: createdTempURL)` cleanup block, `loadedTempURL`, and the
`extension Data { func writeToTempFile... }` (grep confirms PostDetailView is its only caller).

`SocialMediaPost.swift`: delete the `image: UIImage?` computed property.
`PostHexagonView.swift`: replace

```swift
    private var showImage: Bool {
        post.image != nil
    }
```

with

```swift
    private var showImage: Bool {
        post.mediaItems.contains { $0.type == .image && $0.filename != nil }
    }
```

`PostEntryViewModel.swift`: in `mediaIssues(for:)` replace the byte total:

```swift
        let totalBytes = previewMediaItems.compactMap { mediaStore.size(of: $0.filename) }.reduce(0, +)
```

- [ ] **Step 4: Run tests**

Run: `-only-testing:SocialMediaManagerTests` full unit surface, then
`-only-testing:SocialMediaManagerUITests/PlatformSetupUITests`. Expected: green.

- [ ] **Step 5: Commit**

```bash
git add SocialMediaManager/Logic/MediaFacts.swift SocialMediaManagerTests/MediaFactsTests.swift SocialMediaManagerTests/PostEntryViewModelTests.swift SocialMediaManager/Posts/PostEntryView.swift SocialMediaManager/Posts/PostDetailView.swift SocialMediaManager/Models/SocialMediaPost.swift SocialMediaManager/Posts/PostHexagonView.swift SocialMediaManager/Posts/PostEntryViewModel.swift
git commit -m "Load media previews and playback from files; URL-based extractor

Co-Authored-By: Claude Code <noreply@anthropic.com>"
```

---

### Task 7b: Telegram publisher conversion (plan-defect fix)

**Files:**
- Create: `SocialMediaManager/Logic/MultipartBodyBuilder.swift` (moved + generalized from `FacebookMultipart` in `FacebookPublisher.swift`)
- Modify: `SocialMediaManager/Logic/Publishers/FacebookPublisher.swift` (call sites + type references)
- Modify: `SocialMediaManager/Logic/Publishers/TelegramPublisher.swift`
- Modify: `SocialMediaManagerTests/FacebookMultipartTests.swift` → rename to `MultipartBodyBuilderTests.swift` (type references)
- Create: `SocialMediaManagerTests/TelegramPublisherMediaTests.swift`
- Modify: `SocialMediaManager/Posts/PostEntryView.swift` (folded Task 7 LOW: stale-thumbnail reset)

**Interfaces:**
- Consumes: `MediaStore` (size/url), `MediaItem.filename`, `MediaItemFixtures`.
- Produces: file-scope `enum MultipartBodyBuilder` (same signature as `FacebookMultipart`);
  `TelegramPublisher.init(mediaStore:)` default `.shared`; Telegram image publishes stream from file.

Why: the Task 7 review found `TelegramPublisher.publish` still reads `imageItem.data` — file-backed
posts would silently publish text-only, and Task 8's field removal would break the build. Telegram's
current multipart (chat_id + caption text parts, `photo` file part `filename="image.jpg"`,
`image/jpeg`, standard `\r\n--boundary--\r\n` trailer) is byte-identical in structure to Facebook's
builder output, so the builder generalizes cleanly.

- [ ] **Step 1: Generalize the builder (mechanical move)**

Move the `FacebookMultipart` enum from `FacebookPublisher.swift` to the new
`SocialMediaManager/Logic/MultipartBodyBuilder.swift`, renamed `MultipartBodyBuilder` — signature,
write sequence, and cleanup-on-error behavior UNCHANGED. Update `FacebookPublisher`'s two call
sites. Rename `FacebookMultipartTests.swift` → `MultipartBodyBuilderTests.swift` and update type
references (test bodies unchanged — they prove byte-identical composition).

Run: `-only-testing:SocialMediaManagerTests/MultipartBodyBuilderTests` (git mv the file first so
the synchronized group picks up the rename). Expected: 2/2 green — the FB conversion is untouched.

- [ ] **Step 2: Write the failing Telegram guard test**

Create `SocialMediaManagerTests/TelegramPublisherMediaTests.swift`:

```swift
//
//  TelegramPublisherMediaTests.swift
//  SocialMediaManagerTests
//
//  Created by D on 2026-12-06.
//

import Foundation
import Testing
@testable import SocialMediaManager

@MainActor
struct TelegramPublisherMediaTests {
    private func credentials() -> PlatformCredential {
        var credential = PlatformCredential(apiKey: "bot-token")
        credential.extra = ["chatId": "123456"]
        return credential
    }

    @Test func publish_failsHonestlyWhenImageFileMissing() async throws {
        // Guard fires BEFORE any network call: nil filename + valid credentials.
        let post = SocialMediaPost(
            title: "t", content: "cap",
            mediaItems: [MediaItem(filename: nil, type: .image)],
            selectedPlatforms: [.telegram])
        let result = try await TelegramPublisher().publish(post: post, credentials: credentials())
        #expect(result.status == .failed)
        #expect(result.error.lowercased().contains("missing"))
    }

    @Test func publish_failsHonestlyWhenImageFileDeleted() async throws {
        // A filename that resolves to nothing in the store.
        let post = SocialMediaPost(
            title: "t", content: "cap",
            mediaItems: [MediaItem(filename: "gone.jpg", type: .image)],
            selectedPlatforms: [.telegram])
        let result = try await TelegramPublisher().publish(post: post, credentials: credentials())
        #expect(result.status == .failed)
        #expect(result.error.lowercased().contains("missing"))
    }
}
```

(These must be constructed against an EMPTY/fixture store — `TelegramPublisher()` defaults to
`.shared`; if the shared store could contain `gone.jpg` from another test, inject the fixture store
via the new init instead. Prefer injecting `MediaItemFixtures.store` in both tests.)

Run: `-only-testing:SocialMediaManagerTests/TelegramPublisherMediaTests`
Expected: FAIL — current code sends text (network attempt in tests!) or fails differently. NOTE: if
the current implementation would attempt a REAL network call in the RED run, that is acceptable for
these two guard cases only because today's code falls to `sendMessage` — to keep RED hermetic, the
test expectation is `.failed` + "missing", which the current code cannot satisfy (it returns
`.published`). No network guarantee needed for the ruling; record observed RED behavior.

- [ ] **Step 3: Convert TelegramPublisher**

1. Add the store + init (the class has no explicit init today):

```swift
    private let mediaStore: MediaStore

    init(mediaStore: MediaStore = .shared) {
        self.mediaStore = mediaStore
    }
```

2. In `publish`, replace the image branch and add the honest-failure guard before the text else:

```swift
        if let imageItem = post.mediaItems.first(where: { $0.type == .image }),
           let size = mediaStore.size(of: imageItem.filename), size > 0,
           let fileURL = mediaStore.url(for: imageItem.filename) {
            let messageId = try await sendPhoto(
                token: botToken, chatId: chatId, fileURL: fileURL, caption: post.content)
            return PublicationResult(
                platform: .telegram, post: post, status: .published,
                postURL: "https://t.me/\(chatId)/\(messageId)")
        } else if post.mediaItems.contains(where: { $0.type == .image }) {
            return PublicationResult(
                platform: .telegram, post: post, status: .failed,
                error: "Media file missing — re-attach the image.")
        } else {
            // text-only (or video-only, matching today's semantics) — unchanged sendMessage path
        }
```

3. Convert `sendPhoto` to stream from the file via the shared builder (response parsing and the
   `URLSession.shared` usage unchanged):

```swift
    private func sendPhoto(token: String, chatId: String, fileURL: URL, caption: String) async throws -> String {
        let urlString = "https://api.telegram.org/bot\(token)/sendPhoto"
        guard let url = URL(string: urlString) else { throw TelegramError.invalidURL }

        let multipart = try MultipartBodyBuilder.build(
            textParts: [("chat_id", chatId), ("caption", caption)],
            filePartName: "photo",
            filePartFilename: "image.jpg",
            fileContentType: "image/jpeg",
            sourceURL: fileURL)
        defer { try? FileManager.default.removeItem(at: multipart.url) }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue(multipart.contentType, forHTTPHeaderField: "Content-Type")

        let (data, response) = try await URLSession.shared.upload(for: request, fromFile: multipart.url)
        // ... existing status-code check and message_id parsing, unchanged ...
    }
```

- [ ] **Step 4: Fold the Task 7 LOW — stale thumbnail reset**

In `PostEntryView.swift`'s `VideoThumbnailView.task(id: url)`, change the guard so a nil URL clears
the cached thumbnail (matching `StoredMediaImage`'s reset behavior):

```swift
        .task(id: url) {
            guard let url else { thumbnail = nil; return }
            ...
        }
```

- [ ] **Step 5: Run tests**

`-only-testing:SocialMediaManagerTests/TelegramPublisherMediaTests` (GREEN),
`-only-testing:SocialMediaManagerTests/MultipartBodyBuilderTests` (2/2), then full
`-only-testing:SocialMediaManagerTests` regression. All green.

- [ ] **Step 6: Commit**

```bash
git add SocialMediaManager/Logic/MultipartBodyBuilder.swift SocialMediaManager/Logic/Publishers/FacebookPublisher.swift SocialMediaManager/Logic/Publishers/TelegramPublisher.swift SocialMediaManagerTests/MultipartBodyBuilderTests.swift SocialMediaManagerTests/FacebookMultipartTests.swift SocialMediaManagerTests/TelegramPublisherMediaTests.swift SocialMediaManager/Posts/PostEntryView.swift
git commit -m "Convert Telegram to file-backed multipart; generalize builder

Co-Authored-By: Claude Code <noreply@anthropic.com>"
```

(Rename handling: `git rm`/`git mv` the old FacebookMultipartTests.swift so only the renamed file
is staged.)

---

### Task 8: Remove the legacy data field + orphan sweep

**Files:**
- Modify: `SocialMediaManager/Models/MediaItem.swift` (REMOVE `var data: Data` + `init(data:type:)`)
- Create: `SocialMediaManager/Logic/MediaOrphanSweeper.swift`
- Modify: `SocialMediaManager/Posts/PostsView.swift` (call the sweeper)
- Modify: `SocialMediaManagerTests/SocialMediaManagerTests.swift` (last `MediaItem(data:)` fixtures)

**Interfaces:**
- Consumes: Tasks 1–7 (no production or test reads of `MediaItem.data` may remain).
- Produces: `MediaOrphanSweeper.sweepIfNeeded(modelContext:store:)` (once per process launch).

- [ ] **Step 1: Prove no readers remain**

Run: `grep -rn "\.data\b" SocialMediaManager/ SocialMediaManagerTests/ SocialMediaManagerUITests/ --include="*.swift" | grep -iv "json\|response\|body\|header\|token\|jsonObject\|dataTask\|capturedData\|try?\|let data\|var data\|Data(" | head -20`
and `grep -rn "MediaItem(data:" SocialMediaManager/ SocialMediaManagerTests/ --include="*.swift"`.
Every hit must be a test fixture to migrate (expected remaining: `SocialMediaManagerTests.swift`)
or unrelated (network `data` variables). Migrate the last `MediaItem(data:)` sites in
`SocialMediaManagerTests.swift` to `MediaItemFixtures.make(...)` (methods become `throws`).

- [ ] **Step 2: Remove the field**

In `MediaItem.swift`, delete `var data: Data`, the `init(data:type:)` initializer, and the
migration-window comments; `init(filename:type:)` becomes the only initializer (drop its
`self.data = Data()` line). Build the full project — any missed reader surfaces here.

- [ ] **Step 3: Implement the orphan sweeper**

Create `SocialMediaManager/Logic/MediaOrphanSweeper.swift`:

```swift
//
//  MediaOrphanSweeper.swift
//  SocialMediaManager
//
//  Created by D on 2026-12-06.
//

import Foundation
import SwiftData

/// Deletes media files no MediaItem references. Runs at most once per process
/// launch so in-flight compose previews (whose files exist before any MediaItem
/// is inserted) are never swept mid-session.
enum MediaOrphanSweeper {
    private nonisolated(unsafe) static var hasSwept = false

    @MainActor
    static func sweepIfNeeded(modelContext: ModelContext, store: MediaStore = .shared) {
        guard !hasSwept else { return }
        hasSwept = true
        let referenced = Set(
            ((try? modelContext.fetch(FetchDescriptor<MediaItem>())) ?? [])
                .compactMap(\.filename))
        store.sweepOrphans(referencedFilenames: referenced)
    }
}
```

In `PostsView.swift`, add to the root view's modifiers (next to any existing `.task`):

```swift
        .task {
            MediaOrphanSweeper.sweepIfNeeded(modelContext: modelContext)
        }
```

(`modelContext` comes from the existing `@Environment(\.modelContext)`.)

- [ ] **Step 4: Legacy-store smoke check**

The test simulator carries stores from earlier runs (posts saved by UI tests). The full-suite UI
launch test (`SocialMediaManagerUITestsLaunchTests.testLaunch`, part of Task 9) exercises launch
over a pre-change store — SwiftData's lightweight migration drops the removed attribute and legacy
rows decode with `filename == nil` → graceful fallback. Record the result; a real-device upgrade
check stays a PR-body marker.

- [ ] **Step 5: Commit**

```bash
git add SocialMediaManager/Models/MediaItem.swift SocialMediaManager/Logic/MediaOrphanSweeper.swift SocialMediaManager/Posts/PostsView.swift SocialMediaManagerTests/SocialMediaManagerTests.swift
git commit -m "Remove legacy inline media Data; sweep orphans at launch

Co-Authored-By: Claude Code <noreply@anthropic.com>"
```

---

### Task 9: Full verification, PR, and merge (pre-approved)

**Files:**
- Modify: `docs/ROADMAP.md` (progress note)

- [ ] **Step 1: Full suite**

```bash
mkdir -p /Users/df/git/SocialMediaManager/.superpowers/sdd/2026-12-06-file-backed-media
xcodebuild test -scheme SocialMediaManager -destination 'platform=iOS Simulator,id=58D35A7C-9456-4C9A-94D0-EF40EDA747BB' > /Users/df/git/SocialMediaManager/.superpowers/sdd/2026-12-06-file-backed-media/full-suite.log 2>&1
grep -cE "Test case .*passed" /Users/df/git/SocialMediaManager/.superpowers/sdd/2026-12-06-file-backed-media/full-suite.log
grep -E "Test case .*failed|TEST FAILED|TEST SUCCEEDED" /Users/df/git/SocialMediaManager/.superpowers/sdd/2026-12-06-file-backed-media/full-suite.log | head
```

(Bg-task it if it exceeds the foreground timeout.) Expected: `** TEST SUCCEEDED **`, 0 failures.
Investigate ANY failure before proceeding — no flakiness assumptions without a rerun.

- [ ] **Step 2: Update ROADMAP**

Add a one-line progress note under the App Store prep program marking increment 1
(file-backed media) complete, and commit with the ROADMAP change included in the PR branch.

- [ ] **Step 3: Push, PR, merge**

```bash
git push -u origin feature/file-backed-media
gh pr create --base main --head feature/file-backed-media \
  --title "File-backed media storage (App Store prep increment 1)" \
  --body "$(cat <<'EOF'
## What

Moves all post media out of in-memory SwiftData `Data` into files under Application Support
(`MediaStore`), the first increment of the App Store prep program (memory stability).

- `MediaItem.filename` replaces the inline `data` column; compose writes files at pick time and
  deletes them on removal/cancel; a once-per-launch orphan sweep is the safety net.
- Publishers stream from disk: Instagram/S3 (chunked CommonCrypto SHA256 for the SigV4 payload
  hash + `uploadTask(fromFile:)`), YouTube (resumable PUT from file), Facebook (multipart bodies
  assembled into temp files). TikTok needed a guard-only change — its publisher streams no bytes.
- UI loads previews/playback from file URLs (`AVAssetImageGenerator` thumbnails; `AVPlayer(url:)`
  replaces the temp-file round trip); the metadata extractor takes a URL directly.
- No migration (pre-launch decision): legacy rows get `filename == nil` → placeholder UI and an
  honest "media file missing" publish failure; SwiftData drops the removed attribute on upgrade.

## Testing

Full suite: <N> passed, 0 failed. New coverage: MediaStore (save/url/delete/size/sweep), chunked
file-hash equality + chunk boundaries, Facebook multipart exact composition, missing-file failure
paths per publisher, URL-based extractor.

## Manual verification pending

1. Real-device upgrade over a store containing legacy inline-media posts (lightweight migration).
2. Real-world large-video publish through each platform (memory behavior under load).
3. <record any capturedBody()/file-upload stub deviations from Tasks 3–4 here, or "none">

Spec: `docs/superpowers/specs/2026-12-06-file-backed-media-design.md`
Plan: `docs/superpowers/plans/2026-12-06-file-backed-media.md`

🤖 Generated with [Claude Code](https://claude.com/claude-code)
EOF
)"
```

Replace `<N>` with the Step 1 passing-test count.

Then merge WITHOUT waiting for review — the user pre-approved on 2026-12-06: "if tests pass feel
free to merge PRs without waiting on me" — using `gh pr merge <n> --merge`, then sync main,
delete the feature branch locally and remotely, and report the merge in the session summary.

- [ ] **Step 4: Report** — PR URL, merge commit, suite numbers, markers. Stop (next ROADMAP increment is a fresh brainstorm cycle).

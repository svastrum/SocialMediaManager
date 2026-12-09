# Publish Format Controls — Increment 1 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Land increment 1 of the publish-format-controls spec: media-facts extraction, format
profiles with hard media limits, YouTube classification prediction, per-post selection storage,
selection validation logic, and compose-screen status badges/warnings — with no dead UI controls.

**Architecture:** Pure, simulator-free logic (facts, prediction, profile limits, validation,
selection storage) as small value types and functions on `SocialPlatform`/new files, TDD-first;
AVFoundation wrapper for extraction behind a protocol; compose UI reads computed status from
`PostEntryViewModel`. Selection-based option rows arrive in increment 2 — this plan ships only
what increment 1 consumes, plus the tested logic the spec assigns to increment 1.

**Tech Stack:** Swift 6 (strict concurrency), SwiftUI, SwiftData, AVFoundation, PhotosUI; tests
in Swift Testing (`@Test`/`#expect`) for unit code, XCTest for UI tests.

**Spec:** `docs/superpowers/specs/2026-12-06-publish-format-controls-design.md`

**Spec interpretation (reviewer note):** spec increment 1 lists "model + profiles + validation +
YouTube prediction badge". Selection-based validation (`validate(selection:media:)`) has its UI
consumer only in increment 2; per spec it ships here as pure tested logic. To avoid shipping
validation with no increment-1 consumer at all, the profile also carries **platform hard media
limits** (TikTok ≤ 10 min, Telegram ≤ 50 MB) and the compose screen renders incompatibility
warnings from them. Spec-declared profile fields with no increment-1 consumer
(`formats`, `visibilities`, defaults, `formatLimits`) ship as declarative data, tested for
correctness, consumed in increment 2.

## Global Constraints

- Swift 6 with strict concurrency; `@MainActor` on UI types and SwiftData models; no external dependencies.
- All user-facing strings via `AppStrings` (`String(localized:)`), per `CLAUDE.md`.
- SwiftUI only (no storyboards); follow HIG; disclosure semantics for any expandable row.
- Unit tests: Swift Testing in `SocialMediaManagerTests/`; UI tests: XCTest in `SocialMediaManagerUITests/`.
- Test destination: `platform=iOS Simulator,name=iPhone 17 Pro Test` (iOS 26.5 runtime, device id `58D35A7C-9456-4C9A-94D0-EF40EDA747BB` on the dev machine).
- Run a task's tests with: `xcodebuild test -scheme SocialMediaManager -destination 'platform=iOS Simulator,name=iPhone 17 Pro Test' -only-testing:SocialMediaManagerTests/<SuiteName>`
- Full suite before finishing: `xcodebuild test -scheme SocialMediaManager -destination 'platform=iOS Simulator,name=iPhone 17 Pro Test'`
- Commit after every task; end commit messages with `Co-Authored-By: Claude Code <noreply@anthropic.com>`.
- Unverified platform caps (Instagram Story/feed lengths, Facebook Reel) must carry a
  `// VERIFY:` comment with the date they were assumed, per the spec's open items.

---

### Task 1: Media facts extraction

> **Execution divergence (2026-12-06):** two deviations from the code below, both forced by the
> environment and settled in the SDD ledger. (1) Tests consume pre-generated golden fixtures in
> `SocialMediaManagerTests/TestFixtures/` (generated on the host) instead of an in-test
> `AVAssetWriter` helper: appending pixel buffers on the simulator throws
> `NSInternalInconsistencyException` when `isReadyForMoreMediaData` is NO, and the adaptor path is
> deprecated on current SDKs. (2) The extractor uses the modern async `AVAsset.load` API instead of
> the deprecated sync properties; callers are async anyway (see Task 6). Final code lives in the
> implementation commit.

**Files:**
- Create: `SocialMediaManager/Logic/MediaFacts.swift`
- Test: `SocialMediaManagerTests/MediaFactsTests.swift`

**Interfaces:**
- Produces: `struct MediaFacts: Equatable, Sendable { var durationSeconds: Double; var width: Int; var height: Int; var isVerticalOrSquare: Bool }`, `protocol VideoMetadataExtracting: Sendable { func extract(from data: Data) -> MediaFacts? }`, `struct AVFoundationVideoMetadataExtractor: VideoMetadataExtracting`, test helper `makeTestVideoData(width:height:seconds:)`.

- [ ] **Step 1: Write the failing test** (includes the AVAssetWriter fixture helper used by later tests too)

```swift
// SocialMediaManagerTests/MediaFactsTests.swift
import AVFoundation
import Testing
import Foundation
@testable import SocialMediaManager

/// Writes a solid-color H.264 video of the given size/duration and returns its data.
func makeTestVideoData(width: Int, height: Int, seconds: Double) throws -> Data {
    let url = FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString).appendingPathExtension("mp4")
    let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
    let input = AVAssetWriterInput(
        mediaType: .video,
        outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height,
        ])
    let adaptor = AVAssetWriterInputPixelBufferAdaptor(
        assetWriterInput: input,
        sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32ARGB,
            kCVPixelBufferWidthKey as String: width,
            kCVPixelBufferHeightKey as String: height,
        ])
    writer.add(input)
    writer.startWriting()
    writer.startSession(atSourceTime: .zero)

    let pool = adaptor.pixelBufferPool!
    for frame in 0..<Int(seconds * 30) {
        var pixelBuffer: CVPixelBuffer?
        CVPixelBufferPoolCreatePixelBuffer(nil, pool, &pixelBuffer)
        let buffer = pixelBuffer!
        CVPixelBufferLockBaseAddress(buffer, [])
        memset(CVPixelBufferGetBaseAddress(buffer), 0x80, CVPixelBufferGetDataSize(buffer))
        CVPixelBufferUnlockBaseAddress(buffer, [])
        adaptor.append(buffer, withPresentationTime: CMTime(value: CMTimeValue(frame), timescale: 30))
    }
    input.markAsFinished()
    let finished = DispatchSemaphore(value: 0)
    writer.finishWriting { finished.signal() }
    finished.wait()
    let data = try Data(contentsOf: url)
    try? FileManager.default.removeItem(at: url)
    return data
}

struct MediaFactsTests {
    @Test func extract_reportsDurationAndVerticalAspect() throws {
        let data = try makeTestVideoData(width: 1080, height: 1920, seconds: 2)
        let facts = AVFoundationVideoMetadataExtractor().extract(from: data)
        #expect(facts != nil)
        #expect(abs(facts!.durationSeconds - 2.0) < 0.5)
        #expect(facts!.isVerticalOrSquare == true)
    }

    @Test func extract_reportsLandscapeAspect() throws {
        let data = try makeTestVideoData(width: 1920, height: 1080, seconds: 1)
        let facts = AVFoundationVideoMetadataExtractor().extract(from: data)
        #expect(facts?.isVerticalOrSquare == false)
    }

    @Test func extract_returnsNilForNonVideoData() {
        #expect(AVFoundationVideoMetadataExtractor().extract(from: Data("not video".utf8)) == nil)
    }
}
```

- [ ] **Step 2: Run test to verify it fails**

Run: `xcodebuild test -scheme SocialMediaManager -destination 'platform=iOS Simulator,name=iPhone 17 Pro Test' -only-testing:SocialMediaManagerTests/MediaFactsTests`
Expected: build failure — `cannot find type 'MediaFacts' in scope`.

- [ ] **Step 3: Write minimal implementation**

```swift
// SocialMediaManager/Logic/MediaFacts.swift
// (async AVAsset load API — sync equivalents are deprecated on current SDKs)
import AVFoundation
import Foundation

/// Duration/aspect facts about an attached video, used for format compatibility checks.
struct MediaFacts: Equatable, Sendable {
    var durationSeconds: Double
    var width: Int
    var height: Int

    var isVerticalOrSquare: Bool { width <= height }
}

protocol VideoMetadataExtracting: Sendable {
    func extract(from data: Data) async -> MediaFacts?
}

/// Extracts facts from video data by reading the data as a temporary movie file.
struct AVFoundationVideoMetadataExtractor: VideoMetadataExtracting {
    func extract(from data: Data) async -> MediaFacts? {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: false)
            .appendingPathExtension("mov")
        defer { try? FileManager.default.removeItem(at: url) }
        do {
            try data.write(to: url)
        } catch {
            return nil
        }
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

- [ ] **Step 4: Run test to verify it passes**

Run: same command as Step 2. Expected: 3 tests pass.

- [ ] **Step 5: Commit**

```bash
git add SocialMediaManager/Logic/MediaFacts.swift SocialMediaManagerTests/MediaFactsTests.swift
git commit -m "Add video media-facts extraction

Co-Authored-By: Claude Code <noreply@anthropic.com>"
```

---

### Task 2: YouTube classification prediction

**Files:**
- Create: `SocialMediaManager/Logic/YouTubeClassification.swift`
- Test: `SocialMediaManagerTests/YouTubeClassificationTests.swift`

**Interfaces:**
- Consumes: `MediaFacts` from Task 1.
- Produces: `enum YouTubeClassification: Equatable, Sendable { case short, regular }`, `enum YouTubeFormatPredictor { static func classify(_ facts: MediaFacts?) -> YouTubeClassification }`.

- [ ] **Step 1: Write the failing test**

```swift
// SocialMediaManagerTests/YouTubeClassificationTests.swift
import Testing
@testable import SocialMediaManager

struct YouTubeClassificationTests {
    @Test func classify_isShortForVerticalVideoUnderThreeMinutes() {
        let facts = MediaFacts(durationSeconds: 160, width: 1080, height: 1920)
        #expect(YouTubeFormatPredictor.classify(facts) == .short)
    }

    @Test func classify_isRegularForVerticalVideoOverThreeMinutes() {
        let facts = MediaFacts(durationSeconds: 181, width: 1080, height: 1920)
        #expect(YouTubeFormatPredictor.classify(facts) == .regular)
    }

    @Test func classify_isRegularForLandscapeVideoUnderThreeMinutes() {
        let facts = MediaFacts(durationSeconds: 60, width: 1920, height: 1080)
        #expect(YouTubeFormatPredictor.classify(facts) == .regular)
    }

    @Test func classify_isShortForSquareVideo() {
        let facts = MediaFacts(durationSeconds: 30, width: 1080, height: 1080)
        #expect(YouTubeFormatPredictor.classify(facts) == .short)
    }
}
```

- [ ] **Step 2: Run test to verify it fails**

Run: `-only-testing:SocialMediaManagerTests/YouTubeClassificationTests`
Expected: build failure — `type 'YouTubeFormatPredictor' has no member 'classify'`.

- [ ] **Step 3: Write minimal implementation**

```swift
// SocialMediaManager/Logic/YouTubeClassification.swift
import Foundation

/// How YouTube will classify an attached video. Classification is automatic
/// (duration + aspect ratio); the app only predicts it — there is no API choice.
enum YouTubeClassification: Equatable, Sendable {
    case short
    case regular
}

enum YouTubeFormatPredictor {
    /// YouTube classifies vertical/square videos up to 3 minutes as Shorts.
    static let shortsMaxSeconds: Double = 180

    static func classify(_ facts: MediaFacts?) -> YouTubeClassification {
        guard let facts else { return .regular }
        return facts.isVerticalOrSquare && facts.durationSeconds <= shortsMaxSeconds
            ? .short
            : .regular
    }
}
```

- [ ] **Step 4: Run test to verify it passes**

Run: same as Step 2. Expected: 4 tests pass.

- [ ] **Step 5: Commit**

```bash
git add SocialMediaManager/Logic/YouTubeClassification.swift SocialMediaManagerTests/YouTubeClassificationTests.swift
git commit -m "Add YouTube Shorts classification prediction

Co-Authored-By: Claude Code <noreply@anthropic.com>"
```

---

### Task 3: Publish capabilities profile with hard media limits

**Files:**
- Modify: `SocialMediaManager/Models/SocialPlatform.swift` (append after `configuredPlatforms`)
- Test: `SocialMediaManagerTests/PublishCapabilitiesTests.swift`

**Interfaces:**
- Consumes: nothing from Task 1/2 (pure data + limit checks).
- Produces: `enum PublishFormat: String, Codable, CaseIterable, Sendable { case reel, story, feedVideo, video }`, `enum Visibility: String, Codable, CaseIterable, Sendable { case publicVisibility, friends, privateVisibility, unlisted }` (note: `public`/`private` are Swift keywords — raw values stay `"public"`/`"private"`), `struct FormatLimit: Equatable, Sendable { var maxSeconds: Double?; var requiresVerticalOrSquare: Bool }`, `struct PlatformPublishCapabilities: Sendable { var formats: [PublishFormat]; var defaultFormat: PublishFormat?; var visibilities: [Visibility]; var defaultVisibility: Visibility?; var formatLimits: [PublishFormat: FormatLimit]; var maxVideoSeconds: Double?; var maxMediaBytes: Int? }`, `SocialPlatform.publishCapabilities: PlatformPublishCapabilities`, `enum MediaIssue: Equatable, Sendable { case videoTooLong(limitSeconds: Double, actualSeconds: Double); case mediaTooLarge(limitBytes: Int, actualBytes: Int) }`, `SocialPlatform.mediaIssues(videoDurationSeconds:actualBytes:) -> [MediaIssue]`.

- [ ] **Step 1: Write the failing test**

```swift
// SocialMediaManagerTests/PublishCapabilitiesTests.swift
import Testing
@testable import SocialMediaManager

struct PublishCapabilitiesTests {
    @Test func profiles_declareFormatChoicesOnlyWhereTheApiOffersThem() {
        #expect(SocialPlatform.instagram.publishCapabilities.formats == [.reel, .story, .feedVideo])
        #expect(SocialPlatform.facebook.publishCapabilities.formats == [.reel, .video])
        #expect(SocialPlatform.youTube.publishCapabilities.formats.isEmpty)
        #expect(SocialPlatform.tikTok.publishCapabilities.formats.isEmpty)
        #expect(SocialPlatform.x.publishCapabilities.formats.isEmpty)
        #expect(SocialPlatform.telegram.publishCapabilities.formats.isEmpty)
    }

    @Test func profiles_declareVisibilityOnlyWhereSupported() {
        #expect(SocialPlatform.youTube.publishCapabilities.visibilities == [.publicVisibility, .unlisted, .privateVisibility])
        #expect(SocialPlatform.tikTok.publishCapabilities.visibilities == [.publicVisibility, .friends, .privateVisibility])
        #expect(SocialPlatform.facebook.publishCapabilities.visibilities.isEmpty)
        #expect(SocialPlatform.instagram.publishCapabilities.visibilities.isEmpty)
    }

    @Test func profiles_carryHardMediaLimits() {
        #expect(SocialPlatform.tikTok.publishCapabilities.maxVideoSeconds == 600)
        #expect(SocialPlatform.telegram.publishCapabilities.maxMediaBytes == 50 * 1024 * 1024)
        #expect(SocialPlatform.youTube.publishCapabilities.maxVideoSeconds == nil)
    }

    @Test func mediaIssues_flagsVideoOverPlatformLimit() {
        let issues = SocialPlatform.tikTok.mediaIssues(videoDurationSeconds: 601, actualBytes: nil)
        #expect(issues == [.videoTooLong(limitSeconds: 600, actualSeconds: 601)])
    }

    @Test func mediaIssues_flagsFileOverPlatformLimit() {
        let issues = SocialPlatform.telegram.mediaIssues(videoDurationSeconds: nil, actualBytes: 51 * 1024 * 1024)
        #expect(issues == [.mediaTooLarge(limitBytes: 50 * 1024 * 1024, actualBytes: 51 * 1024 * 1024)])
    }

    @Test func mediaIssues_isEmptyWithinLimits() {
        #expect(SocialPlatform.tikTok.mediaIssues(videoDurationSeconds: 600, actualBytes: nil).isEmpty)
        #expect(SocialPlatform.telegram.mediaIssues(videoDurationSeconds: nil, actualBytes: 1024).isEmpty)
        #expect(SocialPlatform.youTube.mediaIssues(videoDurationSeconds: 3600, actualBytes: nil).isEmpty)
    }
}
```

- [ ] **Step 2: Run test to verify it fails**

Run: `-only-testing:SocialMediaManagerTests/PublishCapabilitiesTests`
Expected: build failure — `value of type 'SocialPlatform' has no member 'publishCapabilities'`.

- [ ] **Step 3: Write minimal implementation**

Append to `SocialPlatform.swift` — the value types at **file scope** (tasks 4, 5, 7 reference
them unqualified), the members inside the enum:

```swift
// MARK: - Publish capabilities (file scope)

enum PublishFormat: String, Codable, CaseIterable, Sendable {
    case reel, story, feedVideo, video
}

enum Visibility: String, Codable, CaseIterable, Sendable {
    case publicVisibility = "public"
    case friends
    case privateVisibility = "private"
    case unlisted
}

struct FormatLimit: Equatable, Sendable {
    var maxSeconds: Double?
    var requiresVerticalOrSquare: Bool
}

struct PlatformPublishCapabilities: Sendable {
    var formats: [PublishFormat]
    var defaultFormat: PublishFormat?
    var visibilities: [Visibility]
    var defaultVisibility: Visibility?
    var formatLimits: [PublishFormat: FormatLimit]
    /// Platform-level hard caps that apply regardless of chosen format.
    var maxVideoSeconds: Double?
    var maxMediaBytes: Int?
}

enum MediaIssue: Equatable, Sendable {
    case videoTooLong(limitSeconds: Double, actualSeconds: Double)
    case mediaTooLarge(limitBytes: Int, actualBytes: Int)
}

// MARK: - SocialPlatform members (inside the enum body)

    var publishCapabilities: PlatformPublishCapabilities {
        switch self {
        case .youTube:
            return PlatformPublishCapabilities(
                formats: [], defaultFormat: nil,
                visibilities: [.publicVisibility, .unlisted, .privateVisibility],
                defaultVisibility: .publicVisibility,
                formatLimits: [:],
                maxVideoSeconds: nil, maxMediaBytes: nil)
        case .facebook:
            // VERIFY 2026-12-06: Reel caps unverified; format choice needs rework against
            // current Graph API (see spec open items).
            return PlatformPublishCapabilities(
                formats: [.reel, .video], defaultFormat: .video,
                visibilities: [], defaultVisibility: nil,
                formatLimits: [.reel: FormatLimit(maxSeconds: 900, requiresVerticalOrSquare: true)],
                maxVideoSeconds: nil, maxMediaBytes: nil)
        case .instagram:
            // VERIFY 2026-12-06: Story/feed caps and whether the current Instagram Login API
            // still exposes a format choice (spec open items).
            return PlatformPublishCapabilities(
                formats: [.reel, .story, .feedVideo], defaultFormat: .reel,
                visibilities: [], defaultVisibility: nil,
                formatLimits: [
                    .story: FormatLimit(maxSeconds: 60, requiresVerticalOrSquare: true),
                    .reel: FormatLimit(maxSeconds: 900, requiresVerticalOrSquare: true),
                    .feedVideo: FormatLimit(maxSeconds: 900, requiresVerticalOrSquare: false),
                ],
                maxVideoSeconds: nil, maxMediaBytes: nil)
        case .telegram:
            return PlatformPublishCapabilities(
                formats: [], defaultFormat: nil,
                visibilities: [], defaultVisibility: nil,
                formatLimits: [:],
                maxVideoSeconds: nil, maxMediaBytes: 50 * 1024 * 1024)
        case .x:
            return PlatformPublishCapabilities(
                formats: [], defaultFormat: nil,
                visibilities: [], defaultVisibility: nil,
                formatLimits: [:],
                maxVideoSeconds: nil, maxMediaBytes: nil)
        case .tikTok:
            return PlatformPublishCapabilities(
                formats: [], defaultFormat: nil,
                visibilities: [.publicVisibility, .friends, .privateVisibility],
                defaultVisibility: .publicVisibility,
                formatLimits: [:],
                maxVideoSeconds: 600, maxMediaBytes: nil)
        }
    }

    /// Platform-level media incompatibilities, independent of any chosen publish option.
    func mediaIssues(videoDurationSeconds: Double?, actualBytes: Int?) -> [MediaIssue] {
        var issues: [MediaIssue] = []
        if let limit = publishCapabilities.maxVideoSeconds,
           let seconds = videoDurationSeconds, seconds > limit {
            issues.append(.videoTooLong(limitSeconds: limit, actualSeconds: seconds))
        }
        if let limit = publishCapabilities.maxMediaBytes,
           let bytes = actualBytes, bytes > limit {
            issues.append(.mediaTooLarge(limitBytes: limit, actualBytes: bytes))
        }
        return issues
    }
```

- [ ] **Step 4: Run test to verify it passes**

Run: same as Step 2. Expected: 6 tests pass.

- [ ] **Step 5: Commit**

```bash
git add SocialMediaManager/Models/SocialPlatform.swift SocialMediaManagerTests/PublishCapabilitiesTests.swift
git commit -m "Add publish capabilities profile with hard media limits

Co-Authored-By: Claude Code <noreply@anthropic.com>"
```

---

### Task 4: Per-post publish selection storage

**Files:**
- Create: `SocialMediaManager/Models/PlatformPublishSelection.swift`
- Modify: `SocialMediaManager/Models/SocialMediaPost.swift` (add attribute + accessors)
- Test: `SocialMediaManagerTests/PlatformPublishSelectionTests.swift`

**Interfaces:**
- Consumes: `PublishFormat`, `Visibility` from Task 3.
- Produces: `struct PlatformPublishSelection: Codable, Equatable, Sendable { var format: PublishFormat?; var visibility: Visibility? }`; on `SocialMediaPost`: `var publishOptions: [SocialPlatform: PlatformPublishSelection]` (computed, backed by a stored Codable `Data` attribute `publishOptionsData`), `func selection(for platform: SocialPlatform) -> PlatformPublishSelection?`, `func setSelection(_ selection: PlatformPublishSelection?, for platform: SocialPlatform)`.

- [ ] **Step 1: Write the failing test**

```swift
// SocialMediaManagerTests/PlatformPublishSelectionTests.swift
// No ModelContainer here on purpose: SocialMediaPost has relationships (MediaItem,
// PublicationResult), so a partial schema crashes at container creation. Attribute
// read/write on a plain instance is sufficient to test the blob round-trip.
import Foundation
import Testing
@testable import SocialMediaManager

struct PlatformPublishSelectionTests {
    @Test func selection_roundTripsThroughPostStorage() {
        let post = SocialMediaPost(title: "t", content: "c", selectedPlatforms: [.instagram])

        post.setSelection(PlatformPublishSelection(format: .story, visibility: nil), for: .instagram)

        #expect(post.selection(for: .instagram) == PlatformPublishSelection(format: .story, visibility: nil))
        #expect(post.selection(for: .telegram) == nil)

        let data = post.publishOptionsData
        #expect(data != nil)
        let decoded = PlatformPublishSelection.decodeStore(data!)
        #expect(decoded[.instagram] == PlatformPublishSelection(format: .story, visibility: nil))
    }

    @Test func selection_isNilForUnsetPlatform() {
        let post = SocialMediaPost(title: "t", content: "c", selectedPlatforms: [])
        #expect(post.selection(for: .facebook) == nil)
    }

    @Test func decodeStore_returnsEmptyForGarbageData() {
        #expect(PlatformPublishSelection.decodeStore(Data("nope".utf8)).isEmpty)
    }
}
```

- [ ] **Step 2: Run test to verify it fails**

Run: `-only-testing:SocialMediaManagerTests/PlatformPublishSelectionTests`
Expected: build failure — `cannot find 'PlatformPublishSelection' in scope`.

- [ ] **Step 3: Write minimal implementation**

```swift
// SocialMediaManager/Models/PlatformPublishSelection.swift
import Foundation

/// Per-platform publish choices the user made for a post (format, visibility).
/// Value data stored as a Codable blob on the post; absent = smart defaults apply.
struct PlatformPublishSelection: Codable, Equatable, Sendable {
    var format: PublishFormat?
    var visibility: Visibility?

    static func decodeStore(_ data: Data) -> [SocialPlatform: PlatformPublishSelection] {
        guard let dict = try? JSONDecoder().decode([String: PlatformPublishSelection].self, from: data) else {
            return [:]
        }
        var result: [SocialPlatform: PlatformPublishSelection] = [:]
        for (key, value) in dict {
            if let platform = SocialPlatform(rawValue: key) {
                result[platform] = value
            }
        }
        return result
    }
}
```

In `SocialMediaPost.swift`, add the stored attribute and accessors:

```swift
    /// Codable blob of per-platform publish selections; see PlatformPublishSelection.
    var publishOptionsData: Data?

    var publishOptions: [SocialPlatform: PlatformPublishSelection] {
        guard let publishOptionsData else { return [:] }
        return PlatformPublishSelection.decodeStore(publishOptionsData)
    }

    func selection(for platform: SocialPlatform) -> PlatformPublishSelection? {
        publishOptions[platform]
    }

    func setSelection(_ selection: PlatformPublishSelection?, for platform: SocialPlatform) {
        var store = publishOptions
        if let selection {
            store[platform] = selection
        } else {
            store[platform] = nil
        }
        if store.isEmpty {
            publishOptionsData = nil
        } else {
            var dict: [String: PlatformPublishSelection] = [:]
            for (platform, selection) in store { dict[platform.rawValue] = selection }
            publishOptionsData = try? JSONEncoder().encode(dict)
        }
    }
```

(Note: `setSelection` encodes the `[String: PlatformPublishSelection]` dictionary directly; the
test's `decodeStore` assertion covers encode/decode symmetry. If the round-trip test fails on
encoding, fix `setSelection`'s encoder usage — do not change the test.)

- [ ] **Step 4: Run test to verify it passes**

Run: same as Step 2. Expected: 3 tests pass.

- [ ] **Step 5: Commit**

```bash
git add SocialMediaManager/Models/PlatformPublishSelection.swift SocialMediaManager/Models/SocialMediaPost.swift SocialMediaManagerTests/PlatformPublishSelectionTests.swift
git commit -m "Add per-post publish selection storage

Co-Authored-By: Claude Code <noreply@anthropic.com>"
```

---

### Task 5: Selection validation logic

**Files:**
- Modify: `SocialMediaManager/Models/SocialPlatform.swift` (append after `mediaIssues`)
- Test: `SocialMediaManagerTests/SelectionValidationTests.swift`

**Interfaces:**
- Consumes: `PlatformPublishSelection` (Task 4), `MediaFacts` (Task 1), `formatLimits` (Task 3).
- Produces: `enum SelectionValidationIssue: Equatable, Sendable { case formatTooLong(limitSeconds: Double, actualSeconds: Double); case formatAspectMismatch(requiresVertical: Bool) }`; `SocialPlatform.validate(selection:mediaFacts:) -> [SelectionValidationIssue]`. UI consumer arrives in increment 2 (disabled options); this ships as pure tested logic per spec.

- [ ] **Step 1: Write the failing test**

```swift
// SocialMediaManagerTests/SelectionValidationTests.swift
import Testing
@testable import SocialMediaManager

struct SelectionValidationTests {
    @Test func validate_flagsFormatOverDurationLimit() {
        let facts = MediaFacts(durationSeconds: 120, width: 1080, height: 1920)
        let selection = PlatformPublishSelection(format: .story, visibility: nil)
        let issues = SocialPlatform.instagram.validate(selection: selection, mediaFacts: facts)
        #expect(issues == [.formatTooLong(limitSeconds: 60, actualSeconds: 120)])
    }

    @Test func validate_flagsFormatAspectMismatch() {
        let facts = MediaFacts(durationSeconds: 30, width: 1920, height: 1080)
        let selection = PlatformPublishSelection(format: .reel, visibility: nil)
        let issues = SocialPlatform.instagram.validate(selection: selection, mediaFacts: facts)
        #expect(issues == [.formatAspectMismatch(requiresVertical: true)])
    }

    @Test func validate_isEmptyForCompatibleSelection() {
        let facts = MediaFacts(durationSeconds: 30, width: 1080, height: 1920)
        let selection = PlatformPublishSelection(format: .reel, visibility: nil)
        #expect(SocialPlatform.instagram.validate(selection: selection, mediaFacts: facts).isEmpty)
    }

    @Test func validate_ignoresFormatsWithoutLimits() {
        let facts = MediaFacts(durationSeconds: 600, width: 1920, height: 1080)
        let selection = PlatformPublishSelection(format: .video, visibility: nil)
        // Facebook .video has no formatLimits entry in increment 1.
        #expect(SocialPlatform.facebook.validate(selection: selection, mediaFacts: facts).isEmpty)
    }
}
```

- [ ] **Step 2: Run test to verify it fails**

Run: `-only-testing:SocialMediaManagerTests/SelectionValidationTests`
Expected: build failure — `value of type 'SocialPlatform' has no member 'validate'`.

- [ ] **Step 3: Write minimal implementation**

Issue enum at file scope in `SocialPlatform.swift` (task 7+ reference it unqualified), `validate`
as an enum member:

```swift
// File scope in SocialPlatform.swift:
enum SelectionValidationIssue: Equatable, Sendable {
    case formatTooLong(limitSeconds: Double, actualSeconds: Double)
    case formatAspectMismatch(requiresVertical: Bool)
}

// Inside the SocialPlatform enum body:

    /// Checks a user selection against the platform's format limits for the attached media.
    func validate(selection: PlatformPublishSelection, mediaFacts: MediaFacts?) -> [SelectionValidationIssue] {
        guard let format = selection.format,
              let limit = publishCapabilities.formatLimits[format] else { return [] }
        var issues: [SelectionValidationIssue] = []
        if let maxSeconds = limit.maxSeconds,
           let facts = mediaFacts, facts.durationSeconds > maxSeconds {
            issues.append(.formatTooLong(limitSeconds: maxSeconds, actualSeconds: facts.durationSeconds))
        }
        if limit.requiresVerticalOrSquare,
           let facts = mediaFacts, !facts.isVerticalOrSquare {
            issues.append(.formatAspectMismatch(requiresVertical: true))
        }
        return issues
    }
```

- [ ] **Step 4: Run test to verify it passes**

Run: same as Step 2. Expected: 4 tests pass.

- [ ] **Step 5: Commit**

```bash
git add SocialMediaManager/Models/SocialPlatform.swift SocialMediaManagerTests/SelectionValidationTests.swift
git commit -m "Add selection validation against format limits

Co-Authored-By: Claude Code <noreply@anthropic.com>"
```

---

### Task 6: Extract metadata at media load and expose facts to the view model

**Files:**
- Modify: `SocialMediaManager/Models/MediaItem.swift` (add optional metadata attributes)
- Modify: `SocialMediaManager/Posts/PostEntryView.swift` (`MediaPickerSection.loadMediaPreview` computes facts off-main)
- Modify: `SocialMediaManager/Posts/PostEntryViewModel.swift` (expose facts)
- Test: `SocialMediaManagerTests/PostEntryViewModelTests.swift` (extend)

**Interfaces:**
- Consumes: `VideoMetadataExtracting` (Task 1).
- Produces: on `MediaItem`: `var videoDurationSeconds: Double?`, `var videoWidth: Int?`, `var videoHeight: Int?`; on `PostEntryViewModel`: `func videoFacts() -> MediaFacts?` (first video item's facts, nil when no video attached).

- [ ] **Step 1: Write the failing test** (append to `PostEntryViewModelTests.swift`)

```swift
    @Test func videoFacts_returnsNilWithoutVideo() {
        let vm = PostEntryViewModel()
        vm.previewMediaItems = [MediaItem(data: Data("img".utf8), type: .image)]
        #expect(vm.videoFacts() == nil)
    }

    @Test func videoFacts_returnsFirstVideoItemFacts() {
        let vm = PostEntryViewModel()
        let video = MediaItem(data: Data("vid".utf8), type: .video)
        video.videoDurationSeconds = 160
        video.videoWidth = 1080
        video.videoHeight = 1920
        vm.previewMediaItems = [video]
        #expect(vm.videoFacts() == MediaFacts(durationSeconds: 160, width: 1080, height: 1920))
    }
```

- [ ] **Step 2: Run test to verify it fails**

Run: `-only-testing:SocialMediaManagerTests/PostEntryViewModelTests`
Expected: build failure — `value of type 'MediaItem' has no member 'videoDurationSeconds'`.

- [ ] **Step 3: Write minimal implementation**

In `MediaItem.swift`, add:

```swift
    /// Video metadata captured at load time (nil for images).
    var videoDurationSeconds: Double?
    var videoWidth: Int?
    var videoHeight: Int?

    var mediaFacts: MediaFacts? {
        guard let videoDurationSeconds, let videoWidth, let videoHeight else { return nil }
        return MediaFacts(durationSeconds: videoDurationSeconds, width: videoWidth, height: videoHeight)
    }
```

In `PostEntryViewModel.swift`, add:

```swift
    /// Facts for the first attached video, used for format predictions and warnings.
    /// (Multiple videos: increment 1 evaluates the first; per-video evaluation is out of scope.)
    func videoFacts() -> MediaFacts? {
        previewMediaItems.first(where: { $0.type == .video })?.mediaFacts
    }
```

In `PostEntryView.swift`'s `MediaPickerSection.loadMediaPreview`, after building each video
`MediaItem`, capture facts off-main:

```swift
    private func loadMediaPreview(from mediaItems: [PhotosPickerItem]) async {
        previewMediaItems = []
        let extractor = AVFoundationVideoMetadataExtractor()
        for item in mediaItems {
            do {
                if let data = try await item.loadTransferable(type: Data.self) {
                    if item.supportedContentTypes.contains(where: { $0.conforms(to: .image) }) {
                        previewMediaItems.append(MediaItem(data: data, type: .image))
                    } else {
                        let mediaItem = MediaItem(data: data, type: .video)
                        if let facts = await extractor.extract(from: data) {
                            mediaItem.videoDurationSeconds = facts.durationSeconds
                            mediaItem.videoWidth = facts.width
                            mediaItem.videoHeight = facts.height
                        }
                        previewMediaItems.append(mediaItem)
                    }
                } else if item.supportedContentTypes.contains(where: { $0.conforms(to: .movie) }) {
                    // thumbnail-only path unchanged
                }
            } catch {
                _postEntryLogger.error("Failed to load media: \(error)")
            }
        }
    }
```

(Keep the existing thumbnail-only `else if` branch body as-is; only the video branch changes.)

- [ ] **Step 4: Run test to verify it passes**

Run: same as Step 2. Expected: all `PostEntryViewModelTests` pass (including the 2 new).

- [ ] **Step 5: Commit**

```bash
git add SocialMediaManager/Models/MediaItem.swift SocialMediaManager/Posts/PostEntryViewModel.swift SocialMediaManager/Posts/PostEntryView.swift SocialMediaManagerTests/PostEntryViewModelTests.swift
git commit -m "Capture video metadata at media load and expose facts to compose view model

Co-Authored-By: Claude Code <noreply@anthropic.com>"
```

---

### Task 7: Compose screen status badges and warnings

**Files:**
- Modify: `SocialMediaManager/Logic/AppStrings.swift`
- Modify: `SocialMediaManager/Posts/PostEntryView.swift` (`PlatformSelectionSection` row status)
- Modify: `SocialMediaManager/Posts/PostEntryViewModel.swift` (status helpers)

**Interfaces:**
- Consumes: `YouTubeFormatPredictor` (Task 2), `mediaIssues` (Task 3), `videoFacts()` (Task 6).
- Produces: on `PostEntryViewModel`: `func youtubePrediction() -> YouTubeClassification?` (nil when no video), `func mediaIssues(for platform: SocialPlatform) -> [MediaIssue]` (max video duration across items + max media bytes across items); row-level rendering in `PlatformSelectionSection`.

- [ ] **Step 1: Write the failing test** (append to `PostEntryViewModelTests.swift`)

```swift
    @Test func youtubePrediction_isNilWithoutVideo() {
        let vm = PostEntryViewModel()
        #expect(vm.youtubePrediction() == nil)
    }

    @Test func youtubePrediction_usesFirstVideoFacts() {
        let vm = PostEntryViewModel()
        let video = MediaItem(data: Data(), type: .video)
        video.videoDurationSeconds = 160
        video.videoWidth = 1080
        video.videoHeight = 1920
        vm.previewMediaItems = [video]
        #expect(vm.youtubePrediction() == .short)
    }

    @Test func mediaIssues_usesWorstCaseAcrossMedia() {
        let vm = PostEntryViewModel()
        let video = MediaItem(data: Data(), type: .video)
        video.videoDurationSeconds = 601
        video.videoWidth = 1080
        video.videoHeight = 1920
        vm.previewMediaItems = [video]
        #expect(vm.mediaIssues(for: .tikTok) == [.videoTooLong(limitSeconds: 600, actualSeconds: 601)])
        #expect(vm.mediaIssues(for: .instagram).isEmpty)
    }
```

- [ ] **Step 2: Run test to verify it fails**

Run: `-only-testing:SocialMediaManagerTests/PostEntryViewModelTests`
Expected: build failure — `value of type 'PostEntryViewModel' has no member 'youtubePrediction'`.

- [ ] **Step 3: Write minimal implementation**

In `PostEntryViewModel.swift`:

```swift
    /// YouTube's automatic classification for the attached video, or nil without video.
    func youtubePrediction() -> YouTubeClassification? {
        guard let facts = videoFacts() else { return nil }
        return YouTubeFormatPredictor.classify(facts)
    }

    /// Platform-level media incompatibilities for the attached media (worst case across items).
    func mediaIssues(for platform: SocialPlatform) -> [MediaIssue] {
        let videos = previewMediaItems.compactMap { $0.type == .video ? $0.mediaFacts : nil }
        let totalBytes = previewMediaItems.reduce(0) { $0 + $1.data.count }
        return platform.mediaIssues(
            videoDurationSeconds: videos.map(\.durationSeconds).max(),
            actualBytes: previewMediaItems.isEmpty ? nil : totalBytes)
    }
```

In `AppStrings.swift`, extend `PostEntry`:

```swift
        public static let youTubeShortBadge = String(localized: "→ Short")
        public static let youTubeRegularBadge = String(localized: "→ Video")
        public static let youTubeShortCaption = String(localized: "Vertical %@ → classified as a Short (vertical ≤ 3:00)")
        public static let youTubeRegularCaption = String(localized: "%@ → posts as a regular video")
        public static let videoTooLongWarning = String(localized: "Video %@ exceeds this platform's %@ limit")
        public static let mediaTooLargeWarning = String(localized: "Attachment %@ exceeds this platform's 50 MB limit")
```

In `PlatformSelectionSection`, render status per row. The section already receives
`availablePlatforms`; add a `viewModel` reference by passing the two helpers as closures or the
whole view model — simplest: pass `PostEntryViewModel` (already `@Observable`, and the section is
private to this file):

```swift
private struct PlatformSelectionSection: View {
    @Binding var selectedPlatforms: Set<SocialPlatform>
    var availablePlatforms: [SocialPlatform]
    var viewModel: PostEntryViewModel

    var body: some View {
        Section {
            if availablePlatforms.isEmpty {
                noPlatformsConfiguredView
            } else {
                ForEach(availablePlatforms, id: \.self) { platform in
                    VStack(alignment: .leading, spacing: 4) {
                        Toggle(platform.rawValue, isOn: Binding(
                            get: { selectedPlatforms.contains(platform) },
                            set: {
                                if $0 {
                                    selectedPlatforms.insert(platform)
                                 } else {
                                    selectedPlatforms.remove(platform)
                                 }
                             }
                         ))
                        rowStatus(for: platform)
                    }
                }
            }
        } header: {
            if !availablePlatforms.isEmpty {
                HStack {
                    Text(AppStrings.PostEntry.publishToSectionHeader)
                    Spacer()
                    Button(allSelected ? AppStrings.PostEntry.deselectAllButton : AppStrings.PostEntry.selectAllButton) {
                        if allSelected {
                            selectedPlatforms = []
                         } else {
                            selectedPlatforms = Set(availablePlatforms)
                         }
                     }
                     .buttonStyle(.plain)
                     .font(.caption)
                }
            }
        }
        .padding()
    }

    private var allSelected: Bool {
        !availablePlatforms.isEmpty && Set(availablePlatforms).isSubset(of: selectedPlatforms)
    }

    @ViewBuilder
    private func rowStatus(for platform: SocialPlatform) -> some View {
        if platform == .youTube, let prediction = viewModel.youtubePrediction() {
            HStack(spacing: 6) {
                Text(prediction == .short
                     ? AppStrings.PostEntry.youTubeShortBadge
                     : AppStrings.PostEntry.youTubeRegularBadge)
                    .font(.caption2)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(Color.secondary.opacity(0.2)))
                Text(caption(for: prediction))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(.leading, 4)
            .accessibilityElement(children: .combine)
        }
        ForEach(Array(viewModel.mediaIssues(for: platform).enumerated()), id: \.offset) { _, issue in
            Text(message(for: issue))
                .font(.caption)
                .foregroundStyle(.orange)
                .padding(.leading, 4)
        }
    }

    private func caption(for prediction: YouTubeClassification) -> String {
        guard let facts = viewModel.videoFacts() else { return "" }
        let duration = Duration.seconds(facts.durationSeconds)
            .formatted(.time(pattern: .minuteSecond))
        switch prediction {
        case .short:
            return String(format: AppStrings.PostEntry.youTubeShortCaption, duration)
        case .regular:
            return String(format: AppStrings.PostEntry.youTubeRegularCaption, duration)
        }
    }

    private func message(for issue: MediaIssue) -> String {
        switch issue {
        case .videoTooLong(let limit, let actual):
            let actualText = Duration.seconds(actual).formatted(.time(pattern: .minuteSecond))
            let limitText = Duration.seconds(limit).formatted(.time(pattern: .minuteSecond))
            return String(format: AppStrings.PostEntry.videoTooLongWarning, actualText, limitText)
        case .mediaTooLarge:
            return AppStrings.PostEntry.mediaTooLargeWarning
        }
    }
}
```

Update the call site in `PostEntryView.body`:

```swift
            PlatformSelectionSection(
                selectedPlatforms: $viewModel.selectedPlatforms,
                availablePlatforms: viewModel.availablePlatforms,
                viewModel: viewModel)
```

- [ ] **Step 4: Run tests and build**

Run: `-only-testing:SocialMediaManagerTests/PostEntryViewModelTests`, then the full suite.
Expected: new tests pass; full suite green.

Manual verification (no XCUITest coverage possible — media attachment isn't scriptable):
launch the app in the simulator, attach a vertical ~2-minute video, confirm the YouTube row shows
"→ Short" with the caption, and a >10-minute video shows the TikTok warning.

- [ ] **Step 5: Commit**

```bash
git add SocialMediaManager/Logic/AppStrings.swift SocialMediaManager/Posts/PostEntryView.swift SocialMediaManager/Posts/PostEntryViewModel.swift SocialMediaManagerTests/PostEntryViewModelTests.swift
git commit -m "Show YouTube prediction badge and media incompatibility warnings in compose

Co-Authored-By: Claude Code <noreply@anthropic.com>"
```

---

### Task 8: Full verification

**Files:** none (verification only).

- [ ] **Step 1: Run the full suite**

Run: `xcodebuild test -scheme SocialMediaManager -destination 'platform=iOS Simulator,name=iPhone 17 Pro Test'`
Expected: all tests pass (previous 97 + new ones; 0 failures).

- [ ] **Step 2: Confirm working tree clean except intended files**

Run: `git status --short` — only the pre-existing deletions (`.claude/settings.json`, old session
txt) should remain uncommitted; everything else committed on `feature/publish-format-controls`.

- [ ] **Step 3: Push and open the increment-1 PR**

Run: `git push -u origin feature/publish-format-controls` then open a PR against
`feature/settings-help-and-platform-filter` (stacked base, since increment 1 builds on feature 1's
`SocialPlatform` changes) — or against `main` once that PR merges, whichever the reviewer prefers.
PR body must summarize increment 1 scope and end with `🤖 Generated with [Claude Code](https://claude.com/claude-code)`.
# Publish Format Controls — Increment 2 Implementation Plan (TikTok visibility)

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Ship the first capability-gated publish option end-to-end: a per-platform disclosure
panel in compose whose Visibility picker appears for TikTok only, persists per post, and reaches
the TikTok request as `privacy_level`.

**Architecture:** Publisher-declared capabilities gate the UI (spec decision 11): a
`PlatformOptionKind` on the `PublishingService` protocol, queried through
`SocialMediaPublisher.supportedOptions(for:)`. Compose holds per-platform
`PlatformPublishSelection` state in `PostEntryViewModel`, applies it to the new post on submit,
and renders a disclosure row (chevron + expandable panel with a `Menu` picker) only for
selected platforms whose publisher declares support. TikTok maps `Visibility` to its documented
`privacy_level` values through pure, tested functions.

**Tech Stack:** Swift 6 (strict concurrency), SwiftUI, SwiftData; Swift Testing for unit/UI-adjacent
tests, XCTest for XCUITest.

**Spec:** `docs/superpowers/specs/2026-12-06-publish-format-controls-design.md`

**Scope divergence (ruling, 2026-12-06):** the spec's increment 2 lists "TikTok + Facebook
visibility". Facebook Page-post privacy parameters could not be verified offline and Pages have no
friends-only audience; shipping an unverifiable picker would violate the spec's own "no dead
controls" rule (decision 6/11). Facebook visibility moves to a later increment together with the
verification; this plan ships TikTok only. The profile/publisher capability plumbing is built
generically so Facebook slots in without rework.

## Global Constraints

- Swift 6 with strict concurrency; `@MainActor` on UI types and SwiftData models; no external dependencies.
- All user-facing strings via `AppStrings` (`String(localized:)`).
- SwiftUI only; HIG-compliant disclosure semantics (expand/collapse announced, ≥ 44 pt targets).
- Unit tests: Swift Testing in `SocialMediaManagerTests/`; UI tests: XCTest in `SocialMediaManagerUITests/`.
- Test destination: `platform=iOS Simulator,id=58D35A7C-9456-4C9A-94D0-EF40EDA747BB`
  (name "iPhone 17 Pro Test"). Focused run:
  `xcodebuild test -scheme SocialMediaManager -destination 'platform=iOS Simulator,id=58D35A7C-9456-4C9A-94D0-EF40EDA747BB' -only-testing:SocialMediaManagerTests/<Suite>`
- Full suite before finishing: `xcodebuild test -scheme SocialMediaManager -destination 'platform=iOS Simulator,id=58D35A7C-9456-4C9A-94D0-EF40EDA747BB'`
- Commit after every task; end commit messages with `Co-Authored-By: Claude Code <noreply@anthropic.com>`.
- Default behavior must not change when no selection exists: TikTok posts keep
  `privacy_level: SELF_ONLY` (the value hardcoded before this increment).

---

### Task 1: Option-kind capability plumbing

**Files:**
- Modify: `SocialMediaManager/Models/SocialPlatform.swift` (file-scope `PlatformOptionKind`)
- Modify: `SocialMediaManager/Logic/Publishers/PublishingService.swift` (protocol requirement + default)
- Modify: `SocialMediaManager/Logic/Publishers/TikTokPublisher.swift` (declare `[.visibility]`)
- Modify: `SocialMediaManager/Logic/SocialMediaPublisher.swift` (query method)
- Test: `SocialMediaManagerTests/SupportedOptionsTests.swift`

**Interfaces:**
- Produces: `enum PlatformOptionKind: Sendable, Equatable { case format, visibility }`;
  `PublishingService.supportedOptions: [PlatformOptionKind]` (protocol requirement, extension
  default `[]`); `SocialMediaPublisher.supportedOptions(for: SocialPlatform) -> [PlatformOptionKind]`.

- [ ] **Step 1: Write the failing test**

```swift
// SocialMediaManagerTests/SupportedOptionsTests.swift
import Testing
@testable import SocialMediaManager

struct SupportedOptionsTests {
    @Test func supportedOptions_declaresVisibilityForTikTokOnly() {
        let publisher = SocialMediaPublisher()
        #expect(publisher.supportedOptions(for: .tikTok) == [.visibility])
        #expect(publisher.supportedOptions(for: .youTube).isEmpty)
        #expect(publisher.supportedOptions(for: .facebook).isEmpty)
        #expect(publisher.supportedOptions(for: .instagram).isEmpty)
        #expect(publisher.supportedOptions(for: .x).isEmpty)
        #expect(publisher.supportedOptions(for: .telegram).isEmpty)
    }
}
```

- [ ] **Step 2: Run test to verify it fails**

Run the focused command with `-only-testing:SocialMediaManagerTests/SupportedOptionsTests`.
Expected: build failure — `value of type 'SocialMediaPublisher' has no member 'supportedOptions'`.

- [ ] **Step 3: Write minimal implementation**

In `SocialPlatform.swift`, at file scope (next to the other capability value types):

```swift
/// A kind of per-platform publish option a publisher may support.
enum PlatformOptionKind: Sendable, Equatable {
    case format
    case visibility
}
```

In `PublishingService.swift`, add the requirement to the protocol and the default in an
extension (a class member alone would not be seen through the existential):

```swift
    /// Option kinds this publisher honors; drives which compose panel rows appear.
    var supportedOptions: [PlatformOptionKind] { get }
```

```swift
extension PublishingService {
    var supportedOptions: [PlatformOptionKind] { [] }
}
```

In `TikTokPublisher.swift`, inside the class:

```swift
    var supportedOptions: [PlatformOptionKind] { [.visibility] }
```

In `SocialMediaPublisher.swift`:

```swift
    /// Option kinds the registered publisher honors for this platform.
    func supportedOptions(for platform: SocialPlatform) -> [PlatformOptionKind] {
        publishers[platform]?.supportedOptions ?? []
    }
```

- [ ] **Step 4: Run test to verify it passes**

Run the focused command. Expected: 1 test passing.

- [ ] **Step 5: Commit**

```bash
git add SocialMediaManager/Models/SocialPlatform.swift SocialMediaManager/Logic/Publishers/PublishingService.swift SocialMediaManager/Logic/Publishers/TikTokPublisher.swift SocialMediaManager/Logic/SocialMediaPublisher.swift SocialMediaManagerTests/SupportedOptionsTests.swift
git commit -m "Declare publisher option kinds, TikTok supports visibility (increment 2, task 1)

Co-Authored-By: Claude Code <noreply@anthropic.com>"
```

---

### Task 2: TikTok visibility → privacy_level mapping

**Files:**
- Modify: `SocialMediaManager/Logic/Publishers/TikTokPublisher.swift`
- Test: `SocialMediaManagerTests/TikTokVisibilityTests.swift`

**Interfaces:**
- Consumes: `Visibility` (increment 1, `SocialPlatform.swift` file scope).
- Produces: `TikTokPublisher.privacyLevel(for: Visibility) -> String` (static).

- [ ] **Step 1: Write the failing test**

```swift
// SocialMediaManagerTests/TikTokVisibilityTests.swift
import Testing
@testable import SocialMediaManager

@MainActor
struct TikTokVisibilityTests {
    @Test func privacyLevel_mapsAllVisibilities() {
        #expect(TikTokPublisher.privacyLevel(for: .publicVisibility) == "PUBLIC_TO_EVERYONE")
        #expect(TikTokPublisher.privacyLevel(for: .friends) == "MUTUAL_FOLLOW_FRIENDS")
        #expect(TikTokPublisher.privacyLevel(for: .privateVisibility) == "SELF_ONLY")
    }

    @Test func privacyLevel_fallsBackToPrivateForUnlisted() {
        // TikTok has no unlisted audience; the closest honest value is private.
        #expect(TikTokPublisher.privacyLevel(for: .unlisted) == "SELF_ONLY")
    }
}
```

- [ ] **Step 2: Run test to verify it fails**

Focused run with `-only-testing:SocialMediaManagerTests/TikTokVisibilityTests`.
Expected: build failure — `type 'TikTokPublisher' has no member 'privacyLevel'`.

- [ ] **Step 3: Write minimal implementation**

```swift
    /// TikTok Content Posting API privacy levels. Unlisted has no TikTok equivalent.
    static func privacyLevel(for visibility: Visibility) -> String {
        switch visibility {
        case .publicVisibility: return "PUBLIC_TO_EVERYONE"
        case .friends: return "MUTUAL_FOLLOW_FRIENDS"
        case .privateVisibility: return "SELF_ONLY"
        case .unlisted: return "SELF_ONLY"
        }
    }
```

- [ ] **Step 4: Run test to verify it passes**

Focused run. Expected: 2 tests passing.

- [ ] **Step 5: Commit**

```bash
git add SocialMediaManager/Logic/Publishers/TikTokPublisher.swift SocialMediaManagerTests/TikTokVisibilityTests.swift
git commit -m "Map Visibility to TikTok privacy levels (increment 2, task 2)

Co-Authored-By: Claude Code <noreply@anthropic.com>"
```

---

### Task 3: Request-body builder + publisher wiring

**Files:**
- Modify: `SocialMediaManager/Logic/Publishers/TikTokPublisher.swift` (`initRequestBody`, `publishVideo`, `publishImage`)
- Test: `SocialMediaManagerTests/TikTokInitBodyTests.swift`

**Interfaces:**
- Consumes: `privacyLevel(for:)` (Task 2), `post.selection(for:)` (increment 1).
- Produces: `TikTokPublisher.initRequestBody(description: String, title: String?, visibility: Visibility, videoInit: Bool) -> [String: Any]`.

- [ ] **Step 1: Write the failing test**

```swift
// SocialMediaManagerTests/TikTokInitBodyTests.swift
import Foundation
import Testing
@testable import SocialMediaManager

@MainActor
struct TikTokInitBodyTests {
    @Test func initRequestBody_videoIncludesTitleAndPrivacy() throws {
        let body = TikTokPublisher.initRequestBody(
            description: "cap", title: "t", visibility: .publicVisibility, videoInit: true)
        let postInfo = try #require(body["post_info"] as? [String: Any])
        #expect(postInfo["privacy_level"] as? String == "PUBLIC_TO_EVERYONE")
        #expect(postInfo["title"] as? String == "t")
        #expect(body["video_init"] is [String: Any])
        #expect(body["image_init"] == nil)
    }

    @Test func initRequestBody_imageOmitsTitle() throws {
        let body = TikTokPublisher.initRequestBody(
            description: "cap", title: "t", visibility: .privateVisibility, videoInit: false)
        let postInfo = try #require(body["post_info"] as? [String: Any])
        #expect(postInfo["title"] == nil)
        #expect(postInfo["privacy_level"] as? String == "SELF_ONLY")
        #expect(body["image_init"] is [String: Any])
    }

    @Test func initRequestBody_defaultsToPrivateWhenTitleNil() throws {
        let body = TikTokPublisher.initRequestBody(
            description: "cap", title: nil, visibility: .friends, videoInit: true)
        let postInfo = try #require(body["post_info"] as? [String: Any])
        #expect(postInfo["title"] == nil)
        #expect(postInfo["privacy_level"] as? String == "MUTUAL_FOLLOW_FRIENDS")
    }
}
```

- [ ] **Step 2: Run test to verify it fails**

Focused run with `-only-testing:SocialMediaManagerTests/TikTokInitBodyTests`.
Expected: build failure — `type 'TikTokPublisher' has no member 'initRequestBody'`.

- [ ] **Step 3: Write minimal implementation**

Add to `TikTokPublisher`:

```swift
    /// Builds the Content Posting API init body. `title` is included for video posts only,
    /// matching the previous hardcoded bodies.
    static func initRequestBody(
        description: String,
        title: String?,
        visibility: Visibility,
        videoInit: Bool
    ) -> [String: Any] {
        var postInfo: [String: Any] = [
            "description": description,
            "privacy_level": privacyLevel(for: visibility),
            "discoverable": false,
        ]
        if videoInit, let title {
            postInfo["title"] = title
        }
        return [
            "post_info": postInfo,
            videoInit ? "video_init" : "image_init": [:],
        ]
    }
```

In `publishVideo`, replace the hardcoded `httpBody` with:

```swift
        let visibility = post.selection(for: .tikTok)?.visibility ?? .privateVisibility
        request.httpBody = try JSONSerialization.data(
            withJSONObject: Self.initRequestBody(
                description: post.content, title: post.title,
                visibility: visibility, videoInit: true))
```

In `publishImage`, replace the hardcoded `httpBody` with:

```swift
        let visibility = post.selection(for: .tikTok)?.visibility ?? .privateVisibility
        request.httpBody = try JSONSerialization.data(
            withJSONObject: Self.initRequestBody(
                description: caption, title: nil,
                visibility: visibility, videoInit: false))
```

(The `?? .privateVisibility` default preserves the pre-increment `SELF_ONLY` behavior.)

- [ ] **Step 4: Run test to verify it passes**

Focused run. Expected: 3 tests passing.

- [ ] **Step 5: Commit**

```bash
git add SocialMediaManager/Logic/Publishers/TikTokPublisher.swift SocialMediaManagerTests/TikTokInitBodyTests.swift
git commit -m "Wire post visibility selection into TikTok init bodies (increment 2, task 3)

Co-Authored-By: Claude Code <noreply@anthropic.com>"
```

---

### Task 4: View-model selection state

**Files:**
- Modify: `SocialMediaManager/Posts/PostEntryViewModel.swift`
- Modify: `SocialMediaManager/Posts/PostEntryView.swift` (`handlePost` applies selections)
- Test: `SocialMediaManagerTests/PostEntryViewModelTests.swift` (extend)

**Interfaces:**
- Consumes: `PlatformPublishSelection` (increment 1), `publishCapabilities.defaultVisibility`.
- Produces: `PostEntryViewModel.selections: [SocialPlatform: PlatformPublishSelection]`;
  `PostEntryViewModel.effectiveVisibility(for:) -> Visibility`.

- [ ] **Step 1: Write the failing test** (append to `PostEntryViewModelTests`)

```swift
    @Test func effectiveVisibility_fallsBackToProfileDefault() {
        let vm = PostEntryViewModel()
        #expect(vm.effectiveVisibility(for: .tikTok) == .publicVisibility)
    }

    @Test func effectiveVisibility_reflectsSelection() {
        let vm = PostEntryViewModel()
        vm.selections[.tikTok] = PlatformPublishSelection(format: nil, visibility: .friends)
        #expect(vm.effectiveVisibility(for: .tikTok) == .friends)
    }
```

- [ ] **Step 2: Run test to verify it fails**

Focused run with `-only-testing:SocialMediaManagerTests/PostEntryViewModelTests`.
Expected: build failure — `value of type 'PostEntryViewModel' has no member 'effectiveVisibility'`.

- [ ] **Step 3: Write minimal implementation**

In `PostEntryViewModel`:

```swift
    /// Per-platform publish choices made in compose; applied to the post on submit.
    var selections: [SocialPlatform: PlatformPublishSelection] = [:]

    /// The visibility that will be used for a platform: the user's choice, else the
    /// profile default, else public.
    func effectiveVisibility(for platform: SocialPlatform) -> Visibility {
        selections[platform]?.visibility
            ?? platform.publishCapabilities.defaultVisibility
            ?? .publicVisibility
    }
```

In `PostEntryView.handlePost`, after `newPost.mediaItems = viewModel.previewMediaItems`:

```swift
        for (platform, selection) in viewModel.selections {
            newPost.setSelection(selection, for: platform)
        }
```

- [ ] **Step 4: Run test to verify it passes**

Focused run. Expected: both new tests pass with the rest of the suite.

- [ ] **Step 5: Commit**

```bash
git add SocialMediaManager/Posts/PostEntryViewModel.swift SocialMediaManager/Posts/PostEntryView.swift SocialMediaManagerTests/PostEntryViewModelTests.swift
git commit -m "Add compose selection state applied on submit (increment 2, task 4)

Co-Authored-By: Claude Code <noreply@anthropic.com>"
```

---

### Task 5: Disclosure panel UI in compose

> **Execution notes (2026-12-06, inline):** four XCUITest pitfalls cost significant time and are
> baked into the committed test: (1) the Settings form has no `Table` trait on iOS 26 — swipe the
> app element instead; (2) `SecureField` placeholders are exposed via `placeholderValue`, with
> `label`/`identifier` empty, so label-based predicates never match (subscript queries work);
> (3) `allCases` renders X *before* TikTok, so a bare "Access Token" query matches X's field —
> take the last match; (4) taps immediately after `swipeUp` land on decelerating fields — settle
> ~0.5 s before tapping. The plan's test snippet below shows the original draft; the committed
> test supersedes it.

**Files:**
- Modify: `SocialMediaManager/Logic/AppStrings.swift`
- Modify: `SocialMediaManager/Posts/PostEntryView.swift` (`PlatformSelectionSection`, call site)
- Test: `SocialMediaManagerUITests/PublishVisibilityUITests.swift`

**Interfaces:**
- Consumes: `SocialMediaPublisher.supportedOptions(for:)` (Task 1),
  `viewModel.selections` / `effectiveVisibility(for:)` (Task 4),
  `platform.publishCapabilities.visibilities`.
- Produces: AppStrings `PlatformOptions` entries; expanded panel with `Menu` picker writing to
  `viewModel.selections`.

- [ ] **Step 1: Write the failing UI test**

```swift
// SocialMediaManagerUITests/PublishVisibilityUITests.swift
import XCTest

final class PublishVisibilityUITests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testTikTokVisibilityPanelAppearsAndPersistsChoice() throws {
        let app = XCUIApplication()
        app.launch()

        // Configure TikTok through Settings. The form virtualizes off-screen sections, so
        // scroll until the TikTok fields exist. Labels "Client Key"/"Client Secret" are
        // unique; "Access Token" also matches the X section, and allCases renders X
        // BEFORE TikTok, so take the LAST match (TikTok is the final section).
        app.buttons["Settings"].tap()
        // The Settings form is not exposed as a Table on iOS 26; swipe the app element.
        let clientKey = app.secureTextFields["Client Key"]
        for _ in 0..<6 where !clientKey.exists {
            app.swipeUp()
            _ = clientKey.waitForExistence(timeout: 0.3)
        }
        XCTAssertTrue(clientKey.waitForExistence(timeout: 3))
        clientKey.tap(); clientKey.typeText("ck")
        let clientSecret = app.secureTextFields["Client Secret"]
        clientSecret.tap(); clientSecret.typeText("cs")
        let accessTokens = app.secureTextFields.matching(
            NSPredicate(format: "label == 'Access Token'")).allElementsBoundByIndex
        let accessToken = accessTokens.last
        accessToken.tap(); accessToken.typeText("at")
        app.buttons["Save"].tap()

        app.buttons["Add post"].tap()
        app.switches["TikTok"].tap()

        // Disclosure affordance exists for TikTok only (only publisher declaring support).
        let optionsButtons = app.buttons.matching(
            NSPredicate(format: "label == 'Post options'")).allElementsBoundByIndex
        XCTAssertEqual(optionsButtons.count, 1, "Only TikTok declares option support")
        optionsButtons[0].tap()

        // Open the visibility menu (its label shows the effective default) and pick Friends.
        let menuLabel = app.buttons["Public"]
        XCTAssertTrue(menuLabel.waitForExistence(timeout: 3))
        menuLabel.tap()
        let friends = app.buttons["Friends"]
        XCTAssertTrue(friends.waitForExistence(timeout: 3))
        friends.tap()

        // Collapsed summary reflects the choice.
        XCTAssertTrue(app.staticTexts["Friends"].waitForExistence(timeout: 3))
    }
}
```

- [ ] **Step 2: Run test to verify it fails**

Run: `xcodebuild test -scheme SocialMediaManager -destination 'platform=iOS Simulator,id=58D35A7C-9456-4C9A-94D0-EF40EDA747BB' -only-testing:SocialMediaManagerUITests/PublishVisibilityUITests`
Expected: failure — no "Post options" button exists yet.

- [ ] **Step 3: Write minimal implementation**

AppStrings, new struct:

```swift
    public struct PlatformOptions {
        public static let visibilityLabel = String(localized: "Visibility")
        public static let visibilityPublic = String(localized: "Public")
        public static let visibilityFriends = String(localized: "Friends")
        public static let visibilityPrivate = String(localized: "Private")
        public static let visibilityUnlisted = String(localized: "Unlisted")
        public static let disclosureLabel = String(localized: "Post options")
    }
```

In `PlatformSelectionSection`, add the publisher query and expansion state:

```swift
    var supportedOptions: (SocialPlatform) -> [PlatformOptionKind]
    @State private var expandedPlatforms: Set<SocialPlatform> = []
```

Replace the row body so each platform row is an HStack (toggle + summary + chevron) with the
panel and status below, inside the existing VStack:

```swift
                ForEach(availablePlatforms, id: \.self) { platform in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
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
                            if hasOptions(for: platform) {
                                if expandedPlatforms.contains(platform) {
                                    Text(summaryLabel(for: platform))
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Button {
                                    toggleExpansion(platform)
                                } label: {
                                    Image(systemName: expandedPlatforms.contains(platform)
                                          ? "chevron.up" : "chevron.down")
                                        .imageScale(.small)
                                }
                                .buttonStyle(.plain)
                                .foregroundStyle(.secondary)
                                .accessibilityLabel(AppStrings.PlatformOptions.disclosureLabel)
                            }
                        }
                        if expandedPlatforms.contains(platform) {
                            visibilityPanel(for: platform)
                        }
                        rowStatus(for: platform)
                    }
                }
```

Helpers:

```swift
    private func hasOptions(for platform: SocialPlatform) -> Bool {
        selectedPlatforms.contains(platform)
            && !supportedOptions(platform).isEmpty
    }

    private func toggleExpansion(_ platform: SocialPlatform) {
        if expandedPlatforms.contains(platform) {
            expandedPlatforms.remove(platform)
        } else {
            expandedPlatforms.insert(platform)
        }
    }

    private func summaryLabel(for platform: SocialPlatform) -> String {
        visibilityLabel(viewModel.effectiveVisibility(for: platform))
    }

    private func visibilityLabel(_ visibility: Visibility) -> String {
        switch visibility {
        case .publicVisibility: return AppStrings.PlatformOptions.visibilityPublic
        case .friends: return AppStrings.PlatformOptions.visibilityFriends
        case .privateVisibility: return AppStrings.PlatformOptions.visibilityPrivate
        case .unlisted: return AppStrings.PlatformOptions.visibilityUnlisted
        }
    }

    @ViewBuilder
    private func visibilityPanel(for platform: SocialPlatform) -> some View {
        HStack {
            Text(AppStrings.PlatformOptions.visibilityLabel)
            Spacer()
            Menu {
                ForEach(platform.publishCapabilities.visibilities, id: \.self) { visibility in
                    Button(visibilityLabel(visibility)) {
                        setVisibility(visibility, for: platform)
                    }
                }
            } label: {
                Text(visibilityLabel(viewModel.effectiveVisibility(for: platform)))
            }
        }
        .padding(.leading, 28)
        .accessibilityElement(children: .contain)
    }

    private func setVisibility(_ visibility: Visibility, for platform: SocialPlatform) {
        var selection = viewModel.selections[platform]
            ?? PlatformPublishSelection(format: nil, visibility: nil)
        selection.visibility = visibility
        viewModel.selections[platform] = selection
    }
```

Call site in `PostEntryView`: hold one registry for both the panel query and publishing, and
pass the closure:

```swift
    @State private var registry = SocialMediaPublisher()
```

```swift
            PlatformSelectionSection(
                selectedPlatforms: $viewModel.selectedPlatforms,
                availablePlatforms: viewModel.availablePlatforms,
                viewModel: viewModel,
                supportedOptions: { platform in registry.supportedOptions(for: platform) })
```

and in `handlePost`, replace `let publisher = SocialMediaPublisher()` /
`publisher.publish(post: newPost)` with `registry.publish(post: newPost)`.

- [ ] **Step 4: Run tests**

Run the UI test command from Step 2, then the full suite.
Expected: UI test passes; full suite green.

- [ ] **Step 5: Commit**

```bash
git add SocialMediaManager/Logic/AppStrings.swift SocialMediaManager/Posts/PostEntryView.swift SocialMediaManagerUITests/PublishVisibilityUITests.swift
git commit -m "Add capability-gated visibility disclosure panel to compose (increment 2, task 5)

Co-Authored-By: Claude Code <noreply@anthropic.com>"
```

---

### Task 6: Verification and PR

**Files:** none (verification only).

- [ ] **Step 1: Full suite**

Run: `xcodebuild test -scheme SocialMediaManager -destination 'platform=iOS Simulator,id=58D35A7C-9456-4C9A-94D0-EF40EDA747BB'`
Expected: all pass, 0 failures.

- [ ] **Step 2: Push and PR**

`git push -u origin feature/publish-format-controls-increment-2` and open a PR against `main`
(PR #5 is merged; no stacking needed). Body summarizes increment 2 and notes the Facebook
deferral ruling. End with `🤖 Generated with [Claude Code](https://claude.com/claude-code)`.
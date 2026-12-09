# App Store Preparation Implementation Plan

> **For agentic workers:** Use superpowers:subagent-driven-development or executing-plans to implement this plan task-by-task.

**Goal:** Prepare SocialMediaManager for App Store submission by fixing the PublicationResult persistence bug, adding required Info.plist entries, fixing temp file cleanup, improving error handling, and replacing print() with Logger.

**Architecture:** Minimal, targeted changes across existing files. No new files needed except the Privacy.md (already created) and a new test file.

**Tech Stack:** iOS 16+, SwiftData, SwiftData testing, SwiftUI, Foundation

## Global Constraints
- Target iOS 16+ (existing target)
- No third-party frameworks
- Follow existing code style and formatting
- All SwiftData model properties have defaults or are optional
- No force unwraps introduced
- Use `#expect` for Swift Testing assertions
- Use `task(id:)` for cleanup instead of `onDisappear`

---

### Task 1: Fix PublicationResult schema registration

**Files:**
- Modify: `SocialMediaManager/Logic/DataContainer.swift:22-25`

**Interfaces:**
- Consumes: existing `Schema` initialization
- Produces: `PublicationResult` added to schema

- [ ] **Step 1: Add PublicationResult to schema**

In `DataContainer.swift` lines 22-25, add `PublicationResult.self` to the schema array:

```swift
let schema = Schema([
    SocialMediaPost.self,
    MediaItem.self,
    PublicationResult.self
])
```

- [ ] **Step 2: Verify schema compiles**

    Run: `xcodebuild -project SocialMediaManager.xcodeproj -scheme SocialMediaManager -sdk iphonesimulator -destination 'platform=iOS Simulator,name=iPhone 15' clean build 2>&1 | grep -E '(error:|warning:|BUILD)'`

    Expected: BUILD SUCCEEDED with no errors.

---

### Task 2: Add Info.plist privacy descriptions

**Files:**
- Modify: `SocialMediaManager/SocialMediaManagerApp.swift` (check project for Info.plist location)
- Add to: String catalog or Info.plist directly

**Interfaces:**
- Produces: `NSPhotoLibraryUsageDescription` and `NSPhotoLibraryAddUsageDescription` keys in the app's Info.plist

- [ ] **Step 1: Check project for Info.plist and add keys**

Find the Info.plist location, then add:
- `NSPhotoLibraryUsageDescription` = "This app needs access to your photo library to select images and videos for your social media posts."
- `NSPhotoLibraryAddUsageDescription` = "This app may need to save media to your photo library when uploading content."

- [ ] **Step 2: Verify build still succeeds**

    Run: `xcodebuild -project SocialMediaManager.xcodeproj -scheme SocialMediaManager -sdk iphonesimulator -destination 'platform=iOS Simulator,name=iPhone 15' clean build 2>&1 | grep 'BUILD'`

    Expected: BUILD SUCCEEDED

---

### Task 3: Fix temp video file cleanup in PostDetailView

**Files:**
- Modify: `SocialMediaManager/Posts/PostDetailView.swift`

**Interfaces:**
- Consumes: existing `writeToTempFile` extension
- Produces: temp video file URLs are deleted when the view disappears

- [ ] **Step 1: Track temp file URLs for cleanup**

Add a `@State` property to track created temp file URLs:

```swift
@State private var tempVideoURLs: [URL] = []
```

- [ ] **Step 2: Track URLs when creating temp files**

Modify the `PostMediaItemView` in `PostDetailView` to track created URLs, then add a `task(id:)` modifier:

```swift
task(id: tempVideoURLs) {
    for url in tempVideoURLs {
        try? FileManager.default.removeItem(at: url)
    }
}
```

This ensures temp video files are cleaned up when the detail view is dismissed.

---

### Task 4: Separate save error handling in PostEntryView

**Files:**
- Modify: `SocialMediaManager/Posts/PostEntryView.swift:77-127`

**Interfaces:**
- Consumes: existing `isShowingSaveErrorAlert` state (already exists in PostEntryViewModel)
- Produces: save errors are now shown in a separate alert from publish errors

- [ ] **Step 1: Wrap save() in its own error handler**

In `PostEntryView.handlePost()`, separate the save operation from the publish operation:

```swift
do {
    try modelContext.save()
} catch {
    viewModel.saveError = error
    viewModel.isShowingSaveErrorAlert = true
    viewModel.isLoading = false
    return
}
```

Move the publish logic into a subsequent `do/catch` that only runs after the save succeeds.

---

### Task 5: Replace print() with Logger in publishers

**Files:**
- Modify: `SocialMediaManager/Logic/Publishers/XPublisher.swift`
- Modify: `SocialMediaManager/Logic/Publishers/TelegramPublisher.swift`
- Modify: `SocialMediaManager/Logic/Publishers/YouTubePublisher.swift`
- Modify: `SocialMediaManager/Logic/Publishers/InstagramPublisher.swift`
- Modify: `SocialMediaManager/Logic/Publishers/FacebookPublisher.swift`
- Modify: `SocialMediaManager/Logic/Publishers/TikTokPublisher.swift`

**Interfaces:**
- Consumes: existing `os.Logger` pattern (used in XPublisher and YouTubePublisher already)
- Produces: structured logging replaces print() calls

- [ ] **Step 1: Replace print() calls in each publisher with logger.info/warning**

Replace all `print()` and `print("Error:")` calls with structured Logger calls:
- `print("...")` → `logger.info("...")`
- `print("Error: ...")` → `logger.error("...")`

Files to update:
- `XPublisher.swift`: no print() calls currently (already uses logger)
- `TelegramPublisher.swift`: add logger and replace print() calls
- `YouTubePublisher.swift`: no print() calls (already uses logger)
- `InstagramPublisher.swift`: add logger and replace print() calls
- `FacebookPublisher.swift`: add logger and replace print() calls  
- `TikTokPublisher.swift`: add logger and replace print() calls

- [ ] **Step 2: Verify all publishers compile**

---

### Task 6: Add unit tests for PostEntryViewModel

**Files:**
- Create: `SocialMediaManagerTests/PostEntryViewModelTests.swift`

**Interfaces:**
- Consumes: existing `PostEntryViewModel` and `SocialPlatform`
- Produces: comprehensive unit tests for all computed properties

- [ ] **Step 1: Write tests for computed properties**

Create `PostEntryViewModelTests.swift` with `@Test` macros covering:
- `canPost` returns false when title is empty
- `canPost` returns false when title is non-empty but is loading
- `canPost` returns true when title is non-empty and not loading
- `shouldShowCancelConfirm` returns false when empty and not showing confirmation
- `shouldShowCancelConfirm` returns true when title has content
- `characterCount` matches content string count
- `characterLimit` returns minimum of selected platforms

```swift
import Testing
@testable import SocialMediaManager

struct PostEntryViewModelTests {
    @Test func canPost_returnsFalse_whenTitleIsEmpty() {
        let vm = PostEntryViewModel()
        #expect(vm.canPost == false)
    }
    
    @Test func canPost_returnsFalse_whenLoading() {
        let vm = PostEntryViewModel()
        vm.title = "Test"
        vm.isLoading = true
        #expect(vm.canPost == false)
    }
    
    @Test func canPost_returnsTrue_whenReady() {
        let vm = PostEntryViewModel()
        vm.title = "Test"
        vm.isLoading = false
        #expect(vm.canPost == true)
    }
    
    @Test func shouldShowCancelConfirm_returnsFalse_whenEmpty() {
        let vm = PostEntryViewModel()
        #expect(vm.shouldShowCancelConfirm == false)
    }
    
    @Test func shouldShowCancelConfirm_returnsTrue_whenHasContent() {
        let vm = PostEntryViewModel()
        vm.title = "Test"
        #expect(vm.shouldShowCancelConfirm == true)
    }
    
    @Test func characterCount_matchesContentString() {
        let vm = PostEntryViewModel()
        vm.content = "Hello, world!"
        #expect(vm.characterCount == 13)
    }
    
    @Test func characterLimit_returnsMinimumOfSelectedPlatforms() {
        let vm = PostEntryViewModel()
        vm.selectedPlatforms = [.facebook, .tikTok]
        // TikTok (300) < Facebook (63206)
        #expect(vm.characterLimit == 300)
    }
    
    @Test func characterLimit_returns4000_whenNoPlatforms() {
        let vm = PostEntryViewModel()
        #expect(vm.characterLimit == 4000)
    }
}
```

- [ ] **Step 2: Run tests and verify they pass**

    Run: `swift test --filter PostEntryViewModelTests`

    Expected: All 6 tests PASS

---

## Execution Notes

1. Tasks 1, 2, and 4 are the highest priority (fix bugs before improving code)
2. Task 3 (temp file cleanup) can be done in parallel with tasks 1/4
3. Task 5 (Logger migration) is straightforward refactoring
4. Task 6 (tests) can be done in parallel with any code change tasks

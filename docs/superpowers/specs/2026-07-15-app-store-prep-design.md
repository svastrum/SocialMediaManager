# App Store Preparation Design (2026-07-15)

## Goal

Prepare SocialMediaManager for App Store submission by fixing critical bugs and adding required App Store assets.

## Critical Bug

**PublicationResult not persisted:** `DataContainer.swift` only registers `SocialMediaPost` and `MediaItem` in the schema. `PublicationResult` (the per-platform publish outcomes) is missing, so after an app relaunch all publication results are lost.

**Fix:** Add `PublicationResult.self` to the schema registration. This is a single-line change.

## App Store Requirements

### 1. Info.plist Privacy Descriptions

The app uses PhotosPicker which accesses the photo library. Required entries:
- `NSPhotoLibraryUsageDescription` — already needed, needs a human-readable string in `Localizable.xcstrings`
- `NSPhotoLibraryAddUsageDescription` — needed since PhotosPicker can add content, needs a string

Both go in the app's Info.plist as key strings.

### 2. App Icon

Standard AppIcon asset catalog with 1024x1024 master and derived sizes. This is an Xcode asset catalog addition.

### 3. Launch Screen

Either a LaunchScreen.storyboard or an asset-based launch screen. Since the app has a simple list-based UI, a simple storyboard with the app name and a placeholder works.

## Code Quality

### Video File Cleanup

PostDetailView creates temp video files for playback but never deletes them. Solution:
- Add a cleanup task using `task(id:)` or `onDisappear` modifier
- Delete the temp file URL after the view disappears

### Separate Save Error Handling

In PostEntryView, the save attempt happens inside the same Task as the publish logic. If the save fails, the error is caught in the general catch block and shown as a publish error. This is misleading.

**Fix:** Wrap `modelContext.save()` in its own do/catch with a separate `isShowingSaveErrorAlert`.

### Print to Logger Migration

Several publishers use `print()` for general messages (not structured logging). Replace with `Logger` instances matching the existing publisher pattern.

## Testing

Add unit tests for PostEntryViewModel to cover `characterCount`, `characterLimit`, `canPost`, and `shouldShowCancelConfirm` computed properties.

## Execution Order

1. Fix PublicationResult schema (critical bug)
2. Add Info.plist privacy entries
3. Add app icon and launch screen
4. Fix temp file cleanup
5. Separate save error handling
6. Replace print() with Logger
7. Add view model tests

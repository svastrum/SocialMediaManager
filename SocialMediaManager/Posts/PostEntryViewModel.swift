//
//  PostEntryViewModel.swift
//  SocialMediaManager
//
//  Created by D on 2025-11-20.
//

import PhotosUI
import SwiftUI

@Observable
@MainActor
class PostEntryViewModel {
    var title: String = ""
    var content: String = ""
    var selectedMedia: [PhotosPickerItem] = []
    var previewMediaItems: [MediaItem] = []
    var mediaStore: MediaStore = .shared
    var selectedPlatforms: Set<SocialPlatform> = []
    var availablePlatforms: [SocialPlatform] = []
    var isShowingCancelConfirmation: Bool = false
    var saveError: Error? = nil
    var isShowingSaveErrorAlert: Bool = false
    var publishError: Error? = nil
    var isShowingPublishErrorAlert: Bool = false
    var isLoading: Bool = false
    var mediaLoadErrorMessage: String?
    /// True once `modelContext.save()` has persisted the post: the preview media files
    /// then belong to the post and must not be deleted by compose-sheet cleanup.
    var mediaFilesPersisted = false

    var canPost: Bool {
        !title.isEmpty && !selectedPlatforms.isEmpty && !isLoading
    }

    /// Drafts need anything worth keeping — no title, no platforms required.
    var canSaveDraft: Bool {
        (!title.isEmpty || !content.isEmpty || !previewMediaItems.isEmpty) && !isLoading
    }

    var shouldShowCancelConfirm: Bool {
        !isShowingCancelConfirmation && (!title.isEmpty || !content.isEmpty || !previewMediaItems.isEmpty)
    }

    var characterCount: Int {
        content.count
    }

    var characterLimit: Int {
        guard !selectedPlatforms.isEmpty else { return 4000 }
        return selectedPlatforms.map { $0.characterLimit }.min() ?? 4000
    }

    /// Per-platform publish choices made in compose; applied to the post on submit.
    var selections: [SocialPlatform: PlatformPublishSelection] = [:]

    /// Set when compose edits an existing draft (Task 3): publish updates in place.
    var editingPost: SocialMediaPost?

    /// Prefill for draft edit mode. Media is frozen (spec decision 3): existing items are
    /// attached read-only; ownership is already the post's (mediaFilesPersisted = true).
    func prefill(from post: SocialMediaPost) {
        editingPost = post
        title = post.title
        content = post.content
        selectedPlatforms = Set(post.selectedPlatforms)
        selections = post.publishOptions
        previewMediaItems = post.mediaItems
        mediaFilesPersisted = true
    }

    /// The visibility that will be used for a platform: the user's choice, else the
    /// profile default, else public.
    func effectiveVisibility(for platform: SocialPlatform) -> Visibility {
        selections[platform]?.visibility
            ?? platform.publishCapabilities.defaultVisibility
            ?? .publicVisibility
    }

    /// Facts for the first attached video, used for format predictions and warnings.
    /// (Multiple videos: increment 1 evaluates the first; per-video evaluation is out of scope.)
    func videoFacts() -> MediaFacts? {
        previewMediaItems.first(where: { $0.type == .video })?.mediaFacts
    }

    /// YouTube's automatic classification for the attached video, or nil without video.
    func youtubePrediction() -> YouTubeClassification? {
        guard let facts = videoFacts() else { return nil }
        return YouTubeFormatPredictor.classify(facts)
    }

    /// Platform-level media incompatibilities for the attached media (worst case across items).
    func mediaIssues(for platform: SocialPlatform) -> [MediaIssue] {
        let videos = previewMediaItems.compactMap { $0.type == .video ? $0.mediaFacts : nil }
        let totalBytes = previewMediaItems.compactMap { mediaStore.size(of: $0.filename) }.reduce(0, +)
        return platform.mediaIssues(
            videoDurationSeconds: videos.map(\.durationSeconds).max(),
            actualBytes: previewMediaItems.isEmpty ? nil : totalBytes)
    }

    /// Loads the platforms that have all required credentials configured.
    func refreshAvailablePlatforms(
        provider: () -> [SocialPlatform] = { SocialPlatform.configuredPlatforms() }
    ) {
        availablePlatforms = provider()
    }

    func removeMedia(at offsets: IndexSet) {
        for index in offsets.reversed() {
            // Once the post is persisted, its media files belong to the post
            // (review MAJOR-2): dropping a preview entry must not delete them.
            if !mediaFilesPersisted {
                mediaStore.delete(filename: previewMediaItems[index].filename)
            }
            previewMediaItems.remove(at: index)
            selectedMedia.remove(at: index)
        }
    }

    /// Deletes the compose-preview media files unless the post already owns them
    /// (`mediaFilesPersisted`). Single guarded delete primitive, used by the
    /// dismiss/discard path and by the PhotosPicker selection-replacement path.
    func deletePreviewFilesUnlessPersisted() {
        guard !mediaFilesPersisted else { return }
        for item in previewMediaItems {
            mediaStore.delete(filename: item.filename)
        }
    }

    /// Deletes the compose-preview media files on a dismiss-without-save path.
    /// No-ops once the post is persisted — the files then belong to the post
    /// (its delete handler and the launch-time orphan sweep own their lifecycle).
    func discardPreviewMedia() {
        deletePreviewFilesUnlessPersisted()
    }
}

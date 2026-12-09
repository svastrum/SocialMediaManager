//
//  PostEntryView.swift
//  SocialMediaManager
//
//  Created by D on 2025-11-15.
//

import AVFoundation
import os
import PhotosUI
import SwiftData
import SwiftUI

private let _postEntryLogger = Logger(subsystem: "com.socialmediamanager", category: "PostEntryView")

struct PostEntryView: View {
     @State var viewModel = PostEntryViewModel()
     @State private var registry = SocialMediaPublisher()
     @Environment(\.dismiss) private var dismiss
     @Environment(\.modelContext) private var modelContext
     @Environment(\.accessibilityReduceMotion) private var reduceMotion   // audit A11

    init(editing post: SocialMediaPost? = nil) {
        _viewModel = State(initialValue: {
            let vm = PostEntryViewModel()
            if let post { vm.prefill(from: post) }
            return vm
        }())
    }

    var body: some View {
        ScrollView {
            PostMetadataEntryView(
                title: $viewModel.title,
                content: $viewModel.content,
                characterCount: viewModel.characterCount,
                characterLimit: viewModel.characterLimit
            )
            MediaPickerSection(viewModel: viewModel, selectedMedia: $viewModel.selectedMedia, previewMediaItems: $viewModel.previewMediaItems, mediaStore: viewModel.mediaStore, onRemove: { indices in
                viewModel.removeMedia(at: indices)
             }, isFrozen: viewModel.editingPost != nil)
            PlatformSelectionSection(
                selectedPlatforms: $viewModel.selectedPlatforms,
                availablePlatforms: viewModel.availablePlatforms,
                viewModel: viewModel,
                supportedOptions: { platform in registry.supportedOptions(for: platform) })
         }
         .task {
            viewModel.refreshAvailablePlatforms()
         }
         .scrollDismissesKeyboard(.interactively)
         .navigationTitle(AppStrings.PostEntry.navigationTitle)
         .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button(AppStrings.PostEntry.cancelButton, systemImage: "xmark") {
                    handleCancel()
                 }
                 .disabled(viewModel.isLoading)
                 // Audit A12: Esc cancels (manual marker — no headless keyboard injection).
                 .keyboardShortcut(.cancelAction)
             }
            ToolbarItem(placement: .confirmationAction) {
                Button(AppStrings.PostEntry.postButton, systemImage: "checkmark") {
                    handlePost()
                 }
                 .disabled(!viewModel.canPost)
                 // Audit A12: Return confirms the sheet's primary action.
                 .keyboardShortcut(.defaultAction)
             }
            ToolbarItem(placement: .automatic) {
                Button(AppStrings.PostDraft.saveAsDraftButton, systemImage: "square.and.arrow.down") {
                    handleSaveDraft()
                 }
                 .disabled(!viewModel.canSaveDraft)
                 // Audit A12: ⌘S saves the draft.
                 .keyboardShortcut("s", modifiers: .command)
             }
         }
         .overlay {
            if viewModel.isLoading {
                ProgressView(AppStrings.PostEntry.postingProgress)
                     .padding()
                     .background(Color.secondary.opacity(0.7))
                     .clipShape(.rect(cornerRadius: 10))
                     // Audit A11: respect Reduce Motion — no animation when it's on.
                     .animation(reduceMotion ? nil : .easeInOut, value: viewModel.isLoading)
            }
         }
         .alert(AppStrings.PostEntry.errorSavingPostTitle, isPresented: $viewModel.isShowingSaveErrorAlert, presenting: viewModel.saveError) { error in
            Button("OK") { }
         } message: { error in
            Text(error.localizedDescription)
         }
         .alert(AppStrings.PostEntry.errorPublishingPostTitle, isPresented: $viewModel.isShowingPublishErrorAlert, presenting: viewModel.publishError) { error in
            Button("OK") { }
         } message: { error in
            Text(error.localizedDescription)
         }
         .alert(AppStrings.PostEntry.mediaLoadFailed, isPresented: Binding(
            get: { viewModel.mediaLoadErrorMessage != nil },
            set: { if !$0 { viewModel.mediaLoadErrorMessage = nil } }
         )) {
            Button("OK", role: .cancel) { }
         } message: {
            Text(viewModel.mediaLoadErrorMessage ?? "")
         }
         .confirmationDialog(
            AppStrings.PostEntry.discardConfirmationTitle,
            isPresented: $viewModel.isShowingCancelConfirmation,
            titleVisibility: .visible
         ) {
            Button(AppStrings.PostEntry.cancelButton, role: .cancel) { }
            Button(AppStrings.PostEntry.discardButton, role: .destructive) {
                viewModel.discardPreviewMedia()
                dismiss()
            }
         } message: {
            Text(AppStrings.PostEntry.discardConfirmationMessage)
         }
    }

    private func handleCancel() {
        if viewModel.shouldShowCancelConfirm {
            viewModel.isShowingCancelConfirmation = true
         } else {
            viewModel.discardPreviewMedia()
            dismiss()
         }
    }

    private func handlePost() {
        viewModel.isLoading = true
        let post: SocialMediaPost
        if let editing = viewModel.editingPost {
            // Edit mode (Task 3): update the draft IN PLACE — no insert, timestamp
            // PRESERVED (spec decision 5), media frozen. The attempt clears the draft
            // flag BEFORE publishing (spec decision 4), even if publish then fails.
            post = editing
            post.title = viewModel.title
            post.content = viewModel.content
            post.selectedPlatformsRaw = Array(viewModel.selectedPlatforms).map(\.rawValue)
            post.isDraft = false
        } else {
            let newPost = SocialMediaPost(
                title: viewModel.title,
                content: viewModel.content,
                selectedPlatforms: Array(viewModel.selectedPlatforms)
              )
            newPost.mediaItems = viewModel.previewMediaItems
            post = newPost
            modelContext.insert(newPost)
        }
        for (platform, selection) in viewModel.selections {
            post.setSelection(selection, for: platform)
        }

        Task {
            defer { viewModel.isLoading = false }
            do {
                try modelContext.save()
                // The persisted post owns the media files from here on; compose-sheet
                // cleanup (cancel/discard) must no longer delete them (review F1).
                viewModel.mediaFilesPersisted = true
              } catch {
                viewModel.saveError = error
                viewModel.isShowingSaveErrorAlert = true
                return
              }

            do {
                let results = try await registry.publish(post: post)

                  // Check results for success/partial success
                let hasPublished = results.contains { $0.status == .published }
                let hasFailed = results.contains { $0.status == .failed }
                if hasFailed && hasPublished {
                    viewModel.publishError = NSError(
                        domain: "PostEntryView",
                        code: -1,
                        userInfo: [NSLocalizedDescriptionKey: AppStrings.PostEntry.publishingPartialSuccess]
                       )
                    viewModel.isShowingPublishErrorAlert = true
                  } else if hasPublished {
                      // Success - dismiss immediately
                    dismiss()
                  } else {
                      // All failed - show first error
                    if let firstFailure = results.first(where: { $0.status == .failed }) {
                        viewModel.publishError = NSError(
                            domain: "PostEntryView",
                            code: -1,
                            userInfo: [NSLocalizedDescriptionKey: firstFailure.error]
                          )
                        viewModel.isShowingPublishErrorAlert = true
                       }
                  }
              } catch {
                viewModel.publishError = error
                viewModel.isShowingPublishErrorAlert = true
              }
            if !viewModel.isShowingPublishErrorAlert && !viewModel.isShowingSaveErrorAlert {
                dismiss()
              }
          }
       }

    private func handleSaveDraft() {
        viewModel.isLoading = true
        if let editing = viewModel.editingPost {
            // Edit mode (Task 3): revert the post to draft IN PLACE — no insert,
            // timestamp preserved, media frozen (ownership already the post's).
            editing.title = viewModel.title
            editing.content = viewModel.content
            editing.selectedPlatformsRaw = Array(viewModel.selectedPlatforms).map(\.rawValue)
            editing.isDraft = true
            for (platform, selection) in viewModel.selections {
                editing.setSelection(selection, for: platform)
            }
            do {
                try modelContext.save()
                viewModel.mediaFilesPersisted = true
                dismiss()
            } catch {
                viewModel.isLoading = false
                viewModel.saveError = error
                viewModel.isShowingSaveErrorAlert = true
            }
            return
        }
        let draft = SocialMediaPost(
            title: viewModel.title,
            content: viewModel.content,
            selectedPlatforms: Array(viewModel.selectedPlatforms)
        )
        draft.isDraft = true
        draft.mediaItems = viewModel.previewMediaItems
        for (platform, selection) in viewModel.selections {
            draft.setSelection(selection, for: platform)
        }
        modelContext.insert(draft)
        do {
            try modelContext.save()
            viewModel.mediaFilesPersisted = true   // files belong to the draft now
            dismiss()
        } catch {
            viewModel.isLoading = false
            viewModel.saveError = error
            viewModel.isShowingSaveErrorAlert = true
        }
    }
}

#Preview {
    PostEntryView()
         .sampleDataContainer()
}

// MARK: - Subviews for PostEntryView

private struct PostMetadataEntryView: View {
     @Binding var title: String
     @Binding var content: String
    var characterCount: Int
    var characterLimit: Int

    var body: some View {
        VStack(alignment: .leading) {
            TextField(AppStrings.PostEntry.titlePlaceholder, text: $title)
                 .textFieldStyle(.roundedBorder)
                 .font(.title.bold())
                 .padding(.top, 48)
            Divider()
                 .padding(.top, 12)
            MarkdownEditor(text: $content, placeholder: AppStrings.PostEntry.contentPlaceholder)
                 .padding(.top, 12)
            HStack(spacing: 4) {
                if CharacterCounter.isOverLimit(count: characterCount, limit: characterLimit) {
                    // Visible over-limit marker — color alone is not an accessible signal (audit A7).
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.caption2)
                        .foregroundStyle(.red)
                        .accessibilityHidden(true)   // the counter's label already says "over limit"
                }
                Text("\(characterCount)/\(characterLimit)")
                    .font(.caption)
                    .foregroundStyle(CharacterCounter.isOverLimit(count: characterCount, limit: characterLimit) ? .red : .secondary)
                    .accessibilityLabel(CharacterCounter.voiceOverLabel(count: characterCount, limit: characterLimit))
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
            .padding(.top, 4)
        }
        .padding()
    }
}

private struct MediaPickerSection: View {
    var viewModel: PostEntryViewModel
     @Binding var selectedMedia: [PhotosPickerItem]
     @Binding var previewMediaItems: [MediaItem]
    /// Threaded from the view model for render-time file URLs (avoids a
    /// MainActor-isolated read from this nonisolated view body).
    var mediaStore: MediaStore
    var onRemove: (IndexSet) -> Void
    /// Edit mode (Task 3): the post's media is attached read-only — hide the
    /// PhotosPicker and remove affordances; existing items still render.
    var isFrozen: Bool = false

    var body: some View {
        VStack {
            if isFrozen {
                // Frozen: read-only preview (spec decision 3) — no picker, no remove.
                if !previewMediaItems.isEmpty {
                    MediaScrollView(
                        previewMediaItems: previewMediaItems,
                        onRemove: onRemove,
                        mediaStore: mediaStore,
                        isFrozen: true)
                        .clipShape(.rect(cornerRadius: 16))
                 }
             } else if previewMediaItems.isEmpty {
                // Empty state: the picker's label is the icon-only placeholder —
                // named by the explicit label below (audit A3-1).
                PhotosPicker(selection: $selectedMedia, maxSelectionCount: 10, matching: .any(of: [.images, .videos])) {
                    emptyMediaPlaceholder
                }
                .accessibilityLabel(AppStrings.PostEntry.addMediaButton)
                .onChange(of: selectedMedia) { _, newValue in
                    Task {
                        await loadMediaPreview(from: newValue)
                    }
                 }
             } else {
                // Audit A3-2: with media present, the strip is a SIBLING of the
                // picker — nested interactive controls inside a button label are
                // unreliable for VoiceOver activation. The picker becomes a compact
                // add/replace affordance below the strip. (Selection semantics are
                // unchanged: a new pick replaces the preview, as before.)
                MediaScrollView(
                    previewMediaItems: previewMediaItems,
                    onRemove: onRemove,
                    mediaStore: mediaStore)
                    .clipShape(.rect(cornerRadius: 16))
                PhotosPicker(selection: $selectedMedia, maxSelectionCount: 10, matching: .any(of: [.images, .videos])) {
                    Label(AppStrings.PostEntry.addMediaButton, systemImage: "plus.circle.fill")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(Capsule().fill(Color.emberDark))
                }
                .accessibilityLabel(AppStrings.PostEntry.addMediaButton)
                .padding(.top, 4)
                .onChange(of: selectedMedia) { _, newValue in
                    Task {
                        await loadMediaPreview(from: newValue)
                    }
                 }
             }
        }
    }

    private func loadMediaPreview(from mediaItems: [PhotosPickerItem]) async {
        // Drop files from the previous selection before replacing the list — but
        // only while the sheet still owns them: once the post is persisted the
        // files belong to it and must survive a new selection (review MAJOR-2).
        // Routed through the guarded VM method so the decision is unit-tested.
        viewModel.deletePreviewFilesUnlessPersisted()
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
                       let facts = await extractor.extract(from: url) {
                        mediaItem.videoDurationSeconds = facts.durationSeconds
                        mediaItem.videoWidth = facts.width
                        mediaItem.videoHeight = facts.height
                    }
                    previewMediaItems.append(mediaItem)
                }
            } catch {
                _postEntryLogger.error("Failed to load media: \(error.localizedDescription, privacy: .public)")
                viewModel.mediaLoadErrorMessage = "\(AppStrings.PostEntry.mediaLoadFailed): \(error.localizedDescription)"
            }
        }
    }

    private var emptyMediaPlaceholder: some View {
        Image(systemName: "photo.badge.plus.fill")
             .font(.system(.largeTitle, weight: .bold))
             .foregroundStyle(.ember)
             .frame(maxHeight: 250)
             .frame(maxWidth: .infinity, alignment: .center)
             .background(Color(white: 0.4, opacity: 0.32))
             .padding()
    }
}

// MARK: - Extracted View structs

private struct MediaScrollView: View {
    var previewMediaItems: [MediaItem]
    var onRemove: (IndexSet) -> Void
    var mediaStore: MediaStore
    /// Frozen (edit mode): render items without remove buttons.
    var isFrozen: Bool = false

    var body: some View {
        ScrollView(.horizontal) {
            LazyHStack {
                ForEach(previewMediaItems.enumerated(), id: \.element) { index, mediaItem in
                    VStack {
                        PlatformMediaView(
                            mediaItem: mediaItem,
                            mediaURL: mediaStore.url(for: mediaItem.filename))
                        .accessibilityElement()
                        // Audit A3-3: announce the chip's position in the strip.
                        .accessibilityLabel(MediaChipLabel.text(
                            for: mediaItem.type, index: index, total: previewMediaItems.count))
                        if !isFrozen {
                            removeButton(at: index)
                        }
                     }
                     .padding(.top, -20)
                 }
             }
             .padding(.horizontal)
         }
         .frame(maxHeight: 170)   // audit A8: fits the 44pt remove target (was 150)
    }

    private func removeButton(at index: Int) -> some View {
        Button {
            onRemove([index])
         } label: {
            Image(systemName: "xmark.circle.fill")
                 .foregroundStyle(.red)
                 .padding(4)
         }
         // Audit A8: 44×44pt minimum target around the small glyph.
         .frame(minWidth: 44, minHeight: 44)
         .contentShape(Rectangle())
         .accessibilityLabel(AppStrings.PostEntry.removeAttachment)
         .accessibilityHint(AppStrings.PostEntry.removeAttachmentHint)
    }
}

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
    @State private var image: PlatformImage?

    var body: some View {
        Group {
            if let image {
                PlatformImageView(image, contentMode: .fit)
            } else {
                Image(systemName: "photo.badge.exclamationmark")
                    .resizable().scaledToFit()
            }
        }
        .task(id: url) {
            image = url.flatMap { PlatformImageLoader.contentsOfFile($0.path) }
        }
    }
}

private struct VideoThumbnailView: View {
    var url: URL?
    var playIcon: Image
    @State private var thumbnail: PlatformImage?

    var body: some View {
        ZStack {
            if let thumbnail {
                PlatformImageView(thumbnail, contentMode: .fit)
            }
            playIcon
        }
        .task(id: url) {
            guard let url else { thumbnail = nil; return }
            let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
            generator.appliesPreferredTrackTransform = true
            generator.maximumSize = CGSize(width: 400, height: 400)
            if let cgImage = try? await generator.image(at: .zero).image {
                thumbnail = PlatformImageLoader.cgImage(cgImage)
            }
        }
    }
}

private struct PlatformSelectionSection: View {
     @Binding var selectedPlatforms: Set<SocialPlatform>
    var availablePlatforms: [SocialPlatform]
    var viewModel: PostEntryViewModel
    var supportedOptions: (SocialPlatform) -> [PlatformOptionKind]
    @State private var expandedPlatforms: Set<SocialPlatform> = []

    var body: some View {
        Section {
            if availablePlatforms.isEmpty {
                noPlatformsConfiguredView
            } else {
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
                                if expandedPlatforms.contains(platform),
                                   !summaryLabel(for: platform).isEmpty {
                                    Text(summaryLabel(for: platform))
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Button {
                                    toggleExpansion(platform)
                                } label: {
                                    Image(systemName: expandedPlatforms.contains(platform)
                                          ? "chevron.up" : "chevron.down")
                                        .imageScale(.medium)
                                }
                                .buttonStyle(.plain)
                                .foregroundStyle(.secondary)
                                // Audit A8: 44×44pt minimum target (was ~16pt).
                                .frame(minWidth: 44, minHeight: 44)
                                .contentShape(Rectangle())
                                .accessibilityLabel(AppStrings.PlatformOptions.disclosureLabel)
                            }
                        }
                        if expandedPlatforms.contains(platform) {
                            optionsPanel(for: platform)
                        }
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
                     // Audit A8: 44×44pt minimum target (was a ~16pt caption).
                     .frame(minWidth: 44, minHeight: 44)
                     .contentShape(Rectangle())
                }
            }
        }
        .padding()
    }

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
        var parts: [String] = []
        if let format = viewModel.selections[platform]?.format {
            parts.append(formatLabel(format))
        }
        if let visibility = viewModel.selections[platform]?.visibility,
           !platform.publishCapabilities.visibilities.isEmpty {
            parts.append(visibilityLabel(visibility))
        }
        return parts.joined(separator: ", ")
    }

    private func formatLabel(_ format: PublishFormat?) -> String {
        guard let format else { return AppStrings.PlatformOptions.formatAuto }
        switch format {
        case .reel: return AppStrings.PlatformOptions.formatReel
        case .story: return AppStrings.PlatformOptions.formatStory
        case .feedVideo, .video: return AppStrings.PlatformOptions.formatFeedVideo
        }
    }

    private func isFormatDisabled(_ format: PublishFormat, for platform: SocialPlatform) -> Bool {
        let candidate = PlatformPublishSelection(
            format: format, visibility: viewModel.selections[platform]?.visibility)
        return !platform.validate(
            selection: candidate, mediaFacts: viewModel.videoFacts()).isEmpty
    }

    private func setFormat(_ format: PublishFormat, for platform: SocialPlatform) {
        var selection = viewModel.selections[platform]
            ?? PlatformPublishSelection(format: nil, visibility: nil)
        selection.format = format
        viewModel.selections[platform] = selection
    }

    @ViewBuilder
    private func optionsPanel(for platform: SocialPlatform) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if !platform.publishCapabilities.formats.isEmpty {
                formatPanel(for: platform)
            }
            if !platform.publishCapabilities.visibilities.isEmpty {
                visibilityPanel(for: platform)
            }
        }
    }

    @ViewBuilder
    private func formatPanel(for platform: SocialPlatform) -> some View {
        HStack {
            Text(AppStrings.PlatformOptions.formatLabel)
            Spacer()
            Menu {
                ForEach(platform.publishCapabilities.formats, id: \.self) { format in
                    Button(formatLabel(format)) {
                        setFormat(format, for: platform)
                    }
                    .disabled(isFormatDisabled(format, for: platform))
                }
            } label: {
                Text(formatLabel(viewModel.selections[platform]?.format))
            }
        }
        .padding(.leading, 28)
        .accessibilityElement(children: .contain)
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

    private var noPlatformsConfiguredView: some View {
        VStack(spacing: 8) {
            Image(systemName: "key.slash")
                 .font(.title)
                 .foregroundStyle(.secondary)
            Text(AppStrings.PostEntry.noPlatformsConfiguredTitle)
                 .font(.headline)
            Text(AppStrings.PostEntry.noPlatformsConfiguredMessage)
                 .font(.caption)
                 .foregroundStyle(.secondary)
                 .multilineTextAlignment(.center)
         }
         .frame(maxWidth: .infinity)
         .padding(.vertical, 24)
    }

    private var allSelected: Bool {
        !availablePlatforms.isEmpty && Set(availablePlatforms).isSubset(of: selectedPlatforms)
    }
}

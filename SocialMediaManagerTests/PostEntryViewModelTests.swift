//
//  PostEntryViewModelTests.swift
//  SocialMediaManagerTests
//
//  Created by D on 2026-07-15.
//

import Testing
import Foundation
import PhotosUI
import SwiftUI
@testable import SocialMediaManager

@MainActor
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

    @Test func canPost_returnsFalse_whenNoPlatformsSelected() {
        let vm = PostEntryViewModel()
        vm.title = "Test post"
        vm.isLoading = false
        #expect(vm.canPost == false)
    }

    @Test func canPost_returnsTrue_whenReady() {
        let vm = PostEntryViewModel()
        vm.title = "Test post"
        vm.selectedPlatforms.insert(.facebook)
        vm.isLoading = false
        #expect(vm.canPost == true)
    }

    @Test func canPost_returnsFalse_whenLoading_overrideTitle() {
        let vm = PostEntryViewModel()
        vm.title = "Ready"
        vm.content = "Some content"
        vm.isLoading = true
        #expect(vm.canPost == false)
    }

    @Test func shouldShowCancelConfirm_returnsFalse_whenEmptyAndNotShowing() {
        let vm = PostEntryViewModel()
        #expect(vm.shouldShowCancelConfirm == false)
    }

    @Test func shouldShowCancelConfirm_returnsTrue_whenTitleHasContent() {
        let vm = PostEntryViewModel()
        vm.title = "Hello"
        #expect(vm.shouldShowCancelConfirm == true)
    }

    @Test func shouldShowCancelConfirm_returnsTrue_whenContentHasContent() {
        let vm = PostEntryViewModel()
        vm.content = "Some text here"
        #expect(vm.shouldShowCancelConfirm == true)
    }

    @Test func shouldShowCancelConfirm_returnsTrue_whenHasMedia() throws {
        let vm = PostEntryViewModel()
        vm.mediaStore = MediaItemFixtures.store
        let imageData = Data("test".utf8)
        vm.previewMediaItems.append(try MediaItemFixtures.make(data: imageData, type: .image))
        #expect(vm.shouldShowCancelConfirm == true)
    }

    @Test func shouldShowCancelConfirm_returnsFalse_whenShowingConfirmation() {
        let vm = PostEntryViewModel()
        vm.title = "Draft"
        vm.isShowingCancelConfirmation = true
        #expect(vm.shouldShowCancelConfirm == false)
    }

    @Test func characterCount_matchesContentStringCharacterCount() {
        let vm = PostEntryViewModel()
        vm.content = "Hello, world!"
        #expect(vm.characterCount == 13)
    }

    @Test func characterCount_returnsZero_whenEmptyContent() {
        let vm = PostEntryViewModel()
        #expect(vm.characterCount == 0)
    }

    @Test func characterCount_returnsActualCount_forLongText() {
        let vm = PostEntryViewModel()
        vm.content = String(repeating: "a", count: 500)
        #expect(vm.characterCount == 500)
    }

    @Test func characterLimit_returns4000_whenNoPlatformsSelected() {
        let vm = PostEntryViewModel()
        #expect(vm.characterLimit == 4000)
    }

    @Test func characterLimit_returnsMinimumWhenOnePlatform() {
        let vm = PostEntryViewModel()
        vm.selectedPlatforms.insert(.tikTok)
        #expect(vm.characterLimit == 300)
    }

    @Test func characterLimit_returnsMinimumOfMultiplePlatforms() {
        let vm = PostEntryViewModel()
        vm.selectedPlatforms = [.tikTok, .facebook]
        #expect(vm.characterLimit == 300)
    }

    @Test func characterLimit_returnsMinimumBetweenPlatforms() {
        let vm = PostEntryViewModel()
        vm.selectedPlatforms = [.youTube, .x, .instagram]
        #expect(vm.characterLimit == 2200)
    }

    @Test func characterLimit_handlesEmptyPlatformSet() {
        let vm = PostEntryViewModel()
        vm.selectedPlatforms = []
        #expect(vm.characterLimit == 4000)
    }

    @Test func removeMedia_removesAtGivenIndices() throws {
        let vm = PostEntryViewModel()
        vm.mediaStore = MediaItemFixtures.store
        let item1 = PhotosPickerItem(itemIdentifier: "test-item-1")
        let item2 = PhotosPickerItem(itemIdentifier: "test-item-2")
        let item3 = PhotosPickerItem(itemIdentifier: "test-item-3")
        vm.selectedMedia = [item1, item2, item3]
        vm.previewMediaItems = [
            try MediaItemFixtures.make(data: Data("1".utf8), type: .image),
            try MediaItemFixtures.make(data: Data("2".utf8), type: .image),
            try MediaItemFixtures.make(data: Data("3".utf8), type: .image)
        ]
        vm.removeMedia(at: IndexSet([1]))
        #expect(vm.selectedMedia.count == 2)
        #expect(vm.previewMediaItems.count == 2)
    }

    @Test func availablePlatforms_defaultsToEmpty() {
        let vm = PostEntryViewModel()
        #expect(vm.availablePlatforms.isEmpty)
    }

    @Test func refreshAvailablePlatforms_setsAvailablePlatformsFromProvider() {
        let vm = PostEntryViewModel()
        vm.refreshAvailablePlatforms(provider: { [.youTube, .telegram] })
        #expect(vm.availablePlatforms == [.youTube, .telegram])
    }

    @Test func removeMedia_removesMultipleIndices() throws {
        let vm = PostEntryViewModel()
        vm.mediaStore = MediaItemFixtures.store
        let items = (0..<5).map { PhotosPickerItem(itemIdentifier: "test-item-\($0)") }
        vm.selectedMedia = items
        var previews: [MediaItem] = []
        for index in 0..<5 {
            previews.append(try MediaItemFixtures.make(data: Data("\(index)".utf8), type: .image))
        }
        vm.previewMediaItems = previews
        vm.removeMedia(at: IndexSet([0, 2, 4]))
        #expect(vm.selectedMedia.count == 2)
        #expect(vm.previewMediaItems.count == 2)
    }

    @Test func removeMedia_deletesFiles_whenSheetStillOwnsThem() throws {
        let vm = PostEntryViewModel()
        vm.mediaStore = MediaItemFixtures.store
        let kept = try MediaItemFixtures.make(data: Data("kept".utf8), type: .image)
        let removed = try MediaItemFixtures.make(data: Data("removed".utf8), type: .image)
        let keptFilename = try #require(kept.filename)
        let removedFilename = try #require(removed.filename)
        vm.selectedMedia = [
            PhotosPickerItem(itemIdentifier: "keep"),
            PhotosPickerItem(itemIdentifier: "drop")
        ]
        vm.previewMediaItems = [kept, removed]
        vm.removeMedia(at: IndexSet([1]))
        #expect(vm.previewMediaItems.count == 1)
        #expect(vm.mediaStore.url(for: removedFilename) == nil)
        #expect(vm.mediaStore.url(for: keptFilename) != nil)
    }

    @Test func removeMedia_keepsFiles_whenPostAlreadyPersisted() throws {
        let vm = PostEntryViewModel()
        vm.mediaStore = MediaItemFixtures.store
        let kept = try MediaItemFixtures.make(data: Data("kept".utf8), type: .image)
        let removed = try MediaItemFixtures.make(data: Data("removed".utf8), type: .image)
        let removedFilename = try #require(removed.filename)
        vm.selectedMedia = [
            PhotosPickerItem(itemIdentifier: "keep"),
            PhotosPickerItem(itemIdentifier: "drop")
        ]
        vm.previewMediaItems = [kept, removed]
        vm.mediaFilesPersisted = true // post saved; its files must survive (review MAJOR-2)
        vm.removeMedia(at: IndexSet([1]))
        #expect(vm.previewMediaItems.count == 1)
        #expect(vm.selectedMedia.count == 1)
        // The persisted post owns the file: removing the preview entry must not delete it.
        #expect(vm.mediaStore.url(for: removedFilename) != nil)
    }

    @Test func videoFacts_returnsNilWithoutVideo() throws {
        let vm = PostEntryViewModel()
        vm.mediaStore = MediaItemFixtures.store
        vm.previewMediaItems = [try MediaItemFixtures.make(data: Data("img".utf8), type: .image)]
        #expect(vm.videoFacts() == nil)
    }

    @Test func videoFacts_returnsFirstVideoItemFacts() throws {
        let vm = PostEntryViewModel()
        vm.mediaStore = MediaItemFixtures.store
        let video = try MediaItemFixtures.make(data: Data("vid".utf8), type: .video)
        video.videoDurationSeconds = 160
        video.videoWidth = 1080
        video.videoHeight = 1920
        vm.previewMediaItems = [video]
        #expect(vm.videoFacts() == MediaFacts(durationSeconds: 160, width: 1080, height: 1920))
    }

    @Test func youtubePrediction_isNilWithoutVideo() {
        let vm = PostEntryViewModel()
        #expect(vm.youtubePrediction() == nil)
    }

    @Test func youtubePrediction_usesFirstVideoFacts() throws {
        let vm = PostEntryViewModel()
        vm.mediaStore = MediaItemFixtures.store
        let video = try MediaItemFixtures.make(data: Data(), type: .video)
        video.videoDurationSeconds = 160
        video.videoWidth = 1080
        video.videoHeight = 1920
        vm.previewMediaItems = [video]
        #expect(vm.youtubePrediction() == .short)
    }

    @Test func effectiveVisibility_fallsBackToProfileDefault() {
        let vm = PostEntryViewModel()
        #expect(vm.effectiveVisibility(for: .tikTok) == .publicVisibility)
    }

    @Test func effectiveVisibility_reflectsSelection() {
        let vm = PostEntryViewModel()
        vm.selections[.tikTok] = PlatformPublishSelection(format: nil, visibility: .friends)
        #expect(vm.effectiveVisibility(for: .tikTok) == .friends)
    }

    // deletePreviewFilesUnlessPersisted is the guarded primitive the view's
    // loadMediaPreview (selection-replacement) path calls; cover it directly.

    @Test func deletePreviewFilesUnlessPersisted_deletesFiles_whenSheetStillOwnsThem() throws {
        let vm = PostEntryViewModel()
        vm.mediaStore = MediaItemFixtures.store
        let item = try MediaItemFixtures.make(data: Data("img".utf8), type: .image)
        let filename = try #require(item.filename)
        vm.previewMediaItems = [item]
        vm.deletePreviewFilesUnlessPersisted()
        #expect(vm.mediaStore.url(for: filename) == nil)
    }

    @Test func deletePreviewFilesUnlessPersisted_keepsFiles_whenPostAlreadyPersisted() throws {
        let vm = PostEntryViewModel()
        vm.mediaStore = MediaItemFixtures.store
        let item = try MediaItemFixtures.make(data: Data("img".utf8), type: .image)
        let filename = try #require(item.filename)
        vm.previewMediaItems = [item]
        vm.mediaFilesPersisted = true // persisted post owns the files (review MAJOR-2)
        vm.deletePreviewFilesUnlessPersisted()
        #expect(vm.mediaStore.url(for: filename) != nil)
    }

    @Test func discardPreviewMedia_deletesFiles_whenSheetStillOwnsThem() throws {
        let vm = PostEntryViewModel()
        vm.mediaStore = MediaItemFixtures.store
        let item = try MediaItemFixtures.make(data: Data("img".utf8), type: .image)
        let filename = try #require(item.filename)
        vm.previewMediaItems = [item]
        #expect(vm.mediaFilesPersisted == false)
        vm.discardPreviewMedia()
        #expect(vm.mediaStore.url(for: filename) == nil)
    }

    @Test func discardPreviewMedia_keepsFiles_whenPostAlreadyPersisted() throws {
        let vm = PostEntryViewModel()
        vm.mediaStore = MediaItemFixtures.store
        let item = try MediaItemFixtures.make(data: Data("img".utf8), type: .image)
        let filename = try #require(item.filename)
        vm.previewMediaItems = [item]
        vm.mediaFilesPersisted = true // set after modelContext.save() succeeds (F1)
        vm.discardPreviewMedia()
        #expect(vm.mediaStore.url(for: filename) != nil)
    }

    // prefill (draft edit mode) copies the post's state into the view model.
    // prefill already exists — this test is coverage, expected to pass immediately.

    @Test func prefill_copiesPostFieldsIntoViewModel() throws {
        let post = SocialMediaPost(
            title: "Draft title",
            content: "Draft content",
            selectedPlatforms: [.facebook, .telegram]
        )
        post.setSelection(
            PlatformPublishSelection(format: nil, visibility: .friends),
            for: .telegram)
        post.mediaItems = [try MediaItemFixtures.make(data: Data("img".utf8), type: .image)]

        let vm = PostEntryViewModel()
        vm.mediaStore = MediaItemFixtures.store
        vm.prefill(from: post)

        #expect(vm.title == "Draft title")
        #expect(vm.content == "Draft content")
        #expect(vm.selectedPlatforms == [.facebook, .telegram])
        #expect(vm.selections[.telegram] == PlatformPublishSelection(format: nil, visibility: .friends))
        #expect(vm.previewMediaItems.map(\.filename) == post.mediaItems.map(\.filename))
        #expect(vm.editingPost === post)
        #expect(vm.mediaFilesPersisted == true)
    }

    @Test func mediaIssues_usesWorstCaseAcrossMedia() throws {
        let vm = PostEntryViewModel()
        vm.mediaStore = MediaItemFixtures.store
        let video = try MediaItemFixtures.make(data: Data(), type: .video)
        video.videoDurationSeconds = 601
        video.videoWidth = 1080
        video.videoHeight = 1920
        vm.previewMediaItems = [video]
        #expect(vm.mediaIssues(for: .tikTok) == [.videoTooLong(limitSeconds: 600, actualSeconds: 601)])
        #expect(vm.mediaIssues(for: .instagram).isEmpty)
    }
}

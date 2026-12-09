//
//  PostDeletionTests.swift
//  SocialMediaManagerTests
//
//  Created by D on 2026-12-07.
//

import Testing
import Foundation
import SwiftData
@testable import SocialMediaManager

@MainActor
struct PostDeletionTests {

    /// The container must outlive the context: keep it referenced for the
    /// duration of the test (a deallocated container traps inside SwiftData).
    private func inMemoryContainer() throws -> ModelContainer {
        let schema = Schema([SocialMediaPost.self, MediaItem.self, PublicationResult.self])
        let configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        return try ModelContainer(for: schema, configurations: [configuration])
    }

    @Test func delete_removesEveryMediaFile_beforeDeletingPost() throws {
        let container = try inMemoryContainer()
        let context = container.mainContext
        let first = try MediaItemFixtures.make(data: Data("first".utf8), type: .image)
        let second = try MediaItemFixtures.make(data: Data("second".utf8), type: .video)
        let firstFilename = try #require(first.filename)
        let secondFilename = try #require(second.filename)
        let post = SocialMediaPost(title: "Gone", content: "Body", mediaItems: [first, second])
        context.insert(post)
        try context.save()

        try PostDeletion.delete(post, context: context, store: MediaItemFixtures.store)

        // Spec §4: the files are gone...
        #expect(MediaItemFixtures.store.url(for: firstFilename) == nil)
        #expect(MediaItemFixtures.store.url(for: secondFilename) == nil)
        // ...and the post row is deleted.
        let remaining = try context.fetch(FetchDescriptor<SocialMediaPost>())
        #expect(remaining.isEmpty)
    }

    /// Task 2b RED repro: deleting a post that carries BOTH media items and
    /// publication results (the exact shape the UI's Delete flow hits after a
    /// failed publish — see task-2-report.md). Crashed with EXC_BAD_ACCESS in
    /// SwiftData cascade traversal before the fix.
    @Test func delete_postWithMediaAndPublicationResults_leavesNoOrphans() throws {
        let container = try inMemoryContainer()
        let context = container.mainContext
        let media = try MediaItemFixtures.make(data: Data("published-img".utf8), type: .image)
        let filename = try #require(media.filename)
        let post = SocialMediaPost(title: "Published", content: "Body",
                                   mediaItems: [media], selectedPlatforms: [.telegram])
        context.insert(post)
        // Mirrors SocialMediaPublisher.publish(): a failed result whose init
        // sets the `post` back-reference, then attached via the to-many.
        let failure = PublicationResult(platform: .telegram, post: post,
                                        status: .failed, error: "Invalid bot token.",
                                        publishedAt: .now, attempts: 1)
        post.publicationResults = [failure]
        try context.save()

        try PostDeletion.delete(post, context: context, store: MediaItemFixtures.store)

        #expect(try context.fetch(FetchDescriptor<SocialMediaPost>()).isEmpty)
        #expect(try context.fetch(FetchDescriptor<PublicationResult>()).isEmpty)
        #expect(try context.fetch(FetchDescriptor<MediaItem>()).isEmpty)
        // Media file deleted (PostDeletion owns file cleanup).
        #expect(MediaItemFixtures.store.url(for: filename) == nil)
    }

    /// Publication results WITHOUT media — isolates the publication cascade.
    @Test func delete_postWithPublicationResultsOnly_leavesNoOrphans() throws {
        let container = try inMemoryContainer()
        let context = container.mainContext
        let post = SocialMediaPost(title: "Text only", content: "Body",
                                   selectedPlatforms: [.telegram])
        context.insert(post)
        post.publicationResults = [
            PublicationResult(platform: .telegram, post: post, status: .failed, error: "boom")
        ]
        try context.save()

        try PostDeletion.delete(post, context: context, store: MediaItemFixtures.store)

        #expect(try context.fetch(FetchDescriptor<SocialMediaPost>()).isEmpty)
        #expect(try context.fetch(FetchDescriptor<PublicationResult>()).isEmpty)
    }

    /// Variant matching the UI timeline exactly: the post is saved, then
    /// publication results are attached WITHOUT an intervening save
    /// (SocialMediaPublisher.publish() runs after handlePost's save()), then
    /// the delete handler's single save() must cope with cascade-deleting a
    /// post whose children are still pending inserts.
    @Test func delete_postWithUnsavedPublicationResults_doesNotCrash() throws {
        let container = try inMemoryContainer()
        let context = container.mainContext
        let post = SocialMediaPost(title: "Late results", content: "Body",
                                   selectedPlatforms: [.telegram])
        context.insert(post)
        try context.save()  // post persisted — mirrors handlePost's save

        // publish() attaches results afterwards; NO save in between.
        let result = PublicationResult(platform: .telegram, post: post,
                                       status: .failed, error: "Invalid bot token.",
                                       publishedAt: .now, attempts: 1)
        post.publicationResults = [result]
        // (deliberately no context.save() here)

        try PostDeletion.delete(post, context: context, store: MediaItemFixtures.store)

        #expect(try context.fetch(FetchDescriptor<SocialMediaPost>()).isEmpty)
        #expect(try context.fetch(FetchDescriptor<PublicationResult>()).isEmpty)
    }

    /// Disk-backed variant (the app's real configuration) + reads of the
    /// deleted model's relationships afterwards, simulating the detail view
    /// re-rendering against the deleted post before the @Query requery lands.
    @Test func delete_diskBackedPostWithResults_thenReadRelationships() throws {
        let storeURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("PostDeletionDisk-\(UUID().uuidString)", isDirectory: true)
        let schema = Schema([SocialMediaPost.self, MediaItem.self, PublicationResult.self])
        let configuration = ModelConfiguration(schema: schema, url: storeURL)
        let container = try ModelContainer(for: schema, configurations: [configuration])
        defer { try? FileManager.default.removeItem(at: storeURL) }
        let context = container.mainContext

        let post = SocialMediaPost(title: "Disk", content: "Body",
                                   selectedPlatforms: [.telegram])
        context.insert(post)
        try context.save()
        post.publicationResults = [
            PublicationResult(platform: .telegram, post: post, status: .failed, error: "boom")
        ]

        try PostDeletion.delete(post, context: context, store: MediaItemFixtures.store)

        // Simulate a view still bound to the deleted post reading its graph.
        _ = post.publicationResults.count
        _ = post.mediaItems.count
        _ = String(describing: post)

        #expect(try context.fetch(FetchDescriptor<SocialMediaPost>()).isEmpty)
    }

    @Test func delete_toleratesLegacyItemWithoutFilename() throws {
        let container = try inMemoryContainer()
        let context = container.mainContext
        let legacy = MediaItem(filename: nil, type: .image)
        let post = SocialMediaPost(title: "Legacy", content: "", mediaItems: [legacy])
        context.insert(post)
        try context.save()

        try PostDeletion.delete(post, context: context, store: MediaItemFixtures.store)

        #expect(try context.fetch(FetchDescriptor<SocialMediaPost>()).isEmpty)
    }
}
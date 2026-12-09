//
//  SocialMediaManagerTests.swift
//  SocialMediaManagerTests
//
//  Created by D on 2025-11-15.
//

import Testing
import Foundation
@testable import SocialMediaManager

@MainActor
struct SocialMediaManagerTests {

    @Test func testMinimalStandalone() throws {
        let result = "hello"
        #expect(result == "hello")
    }

    @Test func testMediaItemInitialization() throws {
        let imageData = Data("image_data".utf8)
        let mediaItem = try MediaItemFixtures.make(data: imageData, type: .image)

        #expect(mediaItem.filename != nil)
        #expect(mediaItem.type == .image)
    }

    @Test func testSocialMediaPostInitialization() throws {
        let post = SocialMediaPost(
            title: "Test Post",
            content: "This is a test post.",
            mediaItems: [],
            selectedPlatforms: [.facebook])
        let imageData = Data("image_data".utf8)
        let mediaItem = try MediaItemFixtures.make(data: imageData, type: .image)
        mediaItem.post = post

        #expect(post.title == "Test Post")
        #expect(post.mediaItems.count == 1)
    }

    @Test func testSocialMediaPostInitialization2() throws {
        let post = SocialMediaPost(
            title: "Test Post",
            content: "This is a test post.",
            mediaItems: [],
            selectedPlatforms: [.facebook])
        let imageData = Data("image_data".utf8)
        let videoData = Data("video_data".utf8)
        let mediaItem1 = try MediaItemFixtures.make(data: imageData, type: .image)
        let mediaItem2 = try MediaItemFixtures.make(data: videoData, type: .video)
        mediaItem1.post = post
        mediaItem2.post = post

        #expect(post.title == "Test Post")
        #expect(post.mediaItems.count == 2)
    }

    @Test func testSocialMediaPostInitialization3() throws {
        let post = SocialMediaPost(
            title: "Test Post",
            content: "This is a test post.",
            mediaItems: [],
            selectedPlatforms: [.facebook])
        let imageData = Data("image_data".utf8)
        let videoData = Data("video_data".utf8)
        let mediaItem1 = try MediaItemFixtures.make(data: imageData, type: .image)
        let mediaItem2 = try MediaItemFixtures.make(data: videoData, type: .video)
        mediaItem1.post = post
        mediaItem2.post = post

        #expect(post.mediaItems.count == 2)
    }

    @Test func isDraft_defaultsToFalse() {
        let post = SocialMediaPost(title: "t", content: "c")
        #expect(post.isDraft == false)
    }

    @Test func testSocialMediaPostRelationships() throws {
        let post = SocialMediaPost(
            title: "Post with Media",
            content: "Content",
            mediaItems: [],
            selectedPlatforms: [.instagram])
        let imageData = Data("image_data".utf8)
        let mediaItem = try MediaItemFixtures.make(data: imageData, type: .image)
        mediaItem.post = post

        #expect(post.mediaItems.first?.post === post)
    }

}

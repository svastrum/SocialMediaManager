//
//  TikTokInitBodyTests.swift
//  SocialMediaManagerTests
//
//  Created by D on 2026-12-06.
//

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
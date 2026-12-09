//
//  YouTubePublisherTests.swift
//  SocialMediaManagerTests
//
//  Created by D on 2026-12-06.
//

import Foundation
import Testing
@testable import SocialMediaManager

@MainActor
struct YouTubePublisherTests {
    private func videoPost(title: String = "My Video", content: String = "desc") throws -> SocialMediaPost {
        SocialMediaPost(
            title: title, content: content,
            mediaItems: [try MediaItemFixtures.make(data: Data("bytes".utf8), type: .video)],
            selectedPlatforms: [.youTube])
    }

    // MARK: Pure helpers

    @Test func privacyStatus_mapsVisibility() {
        #expect(YouTubePublisher.privacyStatus(for: .publicVisibility) == "public")
        #expect(YouTubePublisher.privacyStatus(for: .unlisted) == "unlisted")
        #expect(YouTubePublisher.privacyStatus(for: .privateVisibility) == "private")
        // `.friends` is not offered for YouTube; map it to the safe value.
        #expect(YouTubePublisher.privacyStatus(for: .friends) == "private")
    }

    @Test func videoTitle_prefersTitleThenContentFirstLine() {
        #expect(YouTubePublisher.videoTitle(title: "My Video", content: "desc") == "My Video")
        #expect(YouTubePublisher.videoTitle(title: "  ", content: "first line\nsecond") == "first line")
        #expect(YouTubePublisher.videoTitle(title: "", content: "") == "Untitled video")
    }

    @Test func videoTitle_truncatesTo100Characters() {
        let long = String(repeating: "a", count: 120)
        #expect(YouTubePublisher.videoTitle(title: long, content: "").count == 100)
    }

    @Test func uploadMetadata_shape() throws {
        let metadata = YouTubePublisher.uploadMetadata(
            title: "T", description: "D", privacyStatus: "unlisted")
        let data = try JSONSerialization.data(withJSONObject: metadata)
        let json = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let snippet = try #require(json["snippet"] as? [String: Any])
        let status = try #require(json["status"] as? [String: Any])
        #expect(snippet["title"] as? String == "T")
        #expect(snippet["description"] as? String == "D")
        #expect(status["privacyStatus"] as? String == "unlisted")
    }

    @Test func uploadMetadata_truncatesDescriptionTo5000Characters() throws {
        // YouTube rejects descriptions over 5000 characters with a 400.
        let metadata = YouTubePublisher.uploadMetadata(
            title: "T", description: String(repeating: "d", count: 5001), privacyStatus: "public")
        let data = try JSONSerialization.data(withJSONObject: metadata)
        let json = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let snippet = try #require(json["snippet"] as? [String: Any])
        #expect((snippet["description"] as? String)?.count == 5000)
    }

    @Test func clientIDAndTokenGuards() {
        var credential = PlatformCredential(apiKey: "")
        #expect(YouTubePublisher.clientID(from: credential) == nil)
        #expect(YouTubePublisher.hasTokens(credential) == false)
        #expect(YouTubePublisher.needsRefresh(credential) == false)

        credential.extra = ["oauthClientId": " 1234567890-abc.apps.googleusercontent.com "]
        #expect(YouTubePublisher.clientID(from: credential) == "1234567890-abc.apps.googleusercontent.com")

        credential.accessToken = "yt-access"
        #expect(YouTubePublisher.hasTokens(credential) == true)

        // No refresh token: nothing to refresh with.
        #expect(YouTubePublisher.needsRefresh(credential) == false)

        credential.refreshToken = "yt-refresh"
        #expect(YouTubePublisher.needsRefresh(credential, now: Date()) == true, "expiresAt nil + refresh token => refresh")

        credential.expiresAt = Date().addingTimeInterval(3600)
        #expect(YouTubePublisher.needsRefresh(credential, now: Date().addingTimeInterval(-3600)) == false,
                "expiresAt far in the future => no refresh")
        #expect(YouTubePublisher.needsRefresh(credential, now: Date().addingTimeInterval(3300)) == true,
                "expiry within 5 minutes => refresh")
    }

    // MARK: Guards (no network involved)

    @Test func publish_failsWhenNotConfigured() async throws {
        let publisher = YouTubePublisher(session: stubSession(), mediaStore: MediaItemFixtures.store)
        let result = try await publisher.publish(
            post: try videoPost(), credentials: PlatformCredential(apiKey: "old-api-key"))
        #expect(result.status == .failed)
        #expect(result.error.lowercased().contains("connect"))
    }

    @Test func publish_failsForImageOnlyPost() async throws {
        let publisher = YouTubePublisher(session: stubSession(), mediaStore: MediaItemFixtures.store)
        let post = SocialMediaPost(
            title: "t", content: "c",
            mediaItems: [try MediaItemFixtures.make(data: Data("img".utf8), type: .image)],
            selectedPlatforms: [.youTube])
        var credential = PlatformCredential(apiKey: "")
        credential.extra = ["oauthClientId": "1234567890-abc.apps.googleusercontent.com"]
        credential.accessToken = "yt-access"
        let result = try await publisher.publish(post: post, credentials: credential)
        #expect(result.status == .failed)
        #expect(result.error.lowercased().contains("image-only"))
    }

    @Test func publish_failsForTextOnlyPost() async throws {
        let publisher = YouTubePublisher(session: stubSession(), mediaStore: MediaItemFixtures.store)
        let post = SocialMediaPost(
            title: "t", content: "c", mediaItems: [], selectedPlatforms: [.youTube])
        var credential = PlatformCredential(apiKey: "")
        credential.extra = ["oauthClientId": "1234567890-abc.apps.googleusercontent.com"]
        credential.accessToken = "yt-access"
        let result = try await publisher.publish(post: post, credentials: credential)
        #expect(result.status == .failed)
        #expect(result.error.lowercased().contains("text-only"))
    }

    @Test func publish_failsWhenMediaFileMissing() async throws {
        let publisher = YouTubePublisher(session: stubSession(), mediaStore: MediaItemFixtures.store)
        let post = SocialMediaPost(
            title: "t", content: "c",
            mediaItems: [MediaItem(filename: nil, type: .video)],
            selectedPlatforms: [.youTube])
        var credential = PlatformCredential(apiKey: "")
        credential.extra = ["oauthClientId": "1234567890-abc.apps.googleusercontent.com"]
        credential.accessToken = "yt-access"
        let result = try await publisher.publish(post: post, credentials: credential)
        #expect(result.status == .failed)
        #expect(result.error.lowercased().contains("missing"))
    }
}

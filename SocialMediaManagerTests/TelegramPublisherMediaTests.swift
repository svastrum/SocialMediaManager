//
//  TelegramPublisherMediaTests.swift
//  SocialMediaManagerTests
//
//  Created by D on 2026-12-06.
//

import Foundation
import Testing
@testable import SocialMediaManager

@MainActor
struct TelegramPublisherMediaTests {
    private func credentials() -> PlatformCredential {
        var credential = PlatformCredential(apiKey: "bot-token")
        credential.extra = ["chatId": "123456"]
        return credential
    }

    @Test func publish_failsHonestlyWhenImageFileMissing() async throws {
        // Guard fires BEFORE any network call: nil filename + valid credentials.
        let post = SocialMediaPost(
            title: "t", content: "cap",
            mediaItems: [MediaItem(filename: nil, type: .image)],
            selectedPlatforms: [.telegram])
        let result = try await TelegramPublisher(mediaStore: MediaItemFixtures.store).publish(post: post, credentials: credentials())
        #expect(result.status == .failed)
        #expect(result.error.lowercased().contains("missing"))
    }

    @Test func publish_failsHonestlyWhenImageFileDeleted() async throws {
        // A filename that resolves to nothing in the store.
        let post = SocialMediaPost(
            title: "t", content: "cap",
            mediaItems: [MediaItem(filename: "gone.jpg", type: .image)],
            selectedPlatforms: [.telegram])
        let result = try await TelegramPublisher(mediaStore: MediaItemFixtures.store).publish(post: post, credentials: credentials())
        #expect(result.status == .failed)
        #expect(result.error.lowercased().contains("missing"))
    }
}
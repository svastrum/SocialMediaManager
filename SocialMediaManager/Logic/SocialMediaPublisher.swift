//
//  SocialMediaPublisher.swift
//  SocialMediaManager
//
//  Created by D on 2025-11-20.
//

import Foundation
import os

private let _publisherLogger = Logger(subsystem: "com.socialmediamanager", category: "SocialMediaPublisher")

@MainActor
final class SocialMediaPublisher {
    private var publishers: [SocialPlatform: PublishingService] = [:]

    init() {
        publishers[.youTube] = YouTubePublisher()
        publishers[.facebook] = FacebookPublisher()
        publishers[.instagram] = InstagramPublisher()
        publishers[.telegram] = TelegramPublisher()
        publishers[.x] = XPublisher()
        publishers[.tikTok] = TikTokPublisher()
    }

    func setPublisher(_ platform: SocialPlatform, _ service: PublishingService) {
        publishers[platform] = service
    }

    /// Option kinds the registered publisher honors for this platform.
    func supportedOptions(for platform: SocialPlatform) -> [PlatformOptionKind] {
        publishers[platform]?.supportedOptions ?? []
    }

    /// Publishes the post to all selected platforms and returns per-platform results.
    /// Results are attached to `post.publicationResults`.
    func publish(post: SocialMediaPost) async throws -> [PublicationResult] {
        var results: [PublicationResult] = []

        for platform in post.selectedPlatforms {
            guard let publisher = publishers[platform] else {
                results.append(PublicationResult(
                    platform: platform,
                    post: post,
                    status: .failed,
                    error: "No publisher found for platform: \(platform.rawValue)",
                    publishedAt: Date.now,
                    attempts: 0
                ))
                continue
            }

            guard let credentialData = KeychainHelper.load(key: platform.keychainKey),
                  let credentials = PlatformCredential.decode(from: credentialData) else {
                results.append(PublicationResult(
                    platform: platform,
                    post: post,
                    status: .failed,
                    error: "No credentials found for \(platform.rawValue)",
                    publishedAt: Date.now,
                    attempts: 0
                ))
                _publisherLogger.error("No credentials found for \(platform.rawValue)")
                continue
            }

            _publisherLogger.info("Attempting to publish to \(platform.rawValue)...")

            let result: PublicationResult
            do {
                result = try await publisher.publish(post: post, credentials: credentials)
            } catch {
                if error is CancellationError {
                    throw error // Fixed: properly re-throws the caught cancellation error
                }
                result = PublicationResult(
                    platform: platform,
                    post: post,
                    status: .failed,
                    error: error.localizedDescription,
                    publishedAt: Date.now,
                    attempts: 1
                )
            }

            results.append(result)
        }

        // Attach results to the post
        post.publicationResults = results
        return results
    }
}

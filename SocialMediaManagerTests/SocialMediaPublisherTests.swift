//
//  SocialMediaPublisherTests.swift
//  SocialMediaManagerTests
//
//  Created by D on 2025-11-20.
//

import Testing
import Foundation
@testable import SocialMediaManager

// MARK: - Mock Publishing Services

@MainActor
class MockYouTubePublisher: PublishingService {
    var publishCalled = false
    var lastPublishedPost: SocialMediaPost?
    var lastCredentials: PlatformCredential?
    var shouldFail = false

    func publish(post: SocialMediaPost, credentials: PlatformCredential) async throws -> PublicationResult {
        publishCalled = true
        lastPublishedPost = post
        lastCredentials = credentials
        print("Mock YouTube Publisher: Publishing post '\(post.title)' with credentials")
        if shouldFail {
            return PublicationResult(platform: .youTube, post: post, status: .failed, error: "Mock publish failed")
           }
        return PublicationResult(platform: .youTube, post: post, status: .published, postURL: "https://www.youtube.com/watch?v=mock123")
       }
}

@MainActor
class MockFacebookPublisher: PublishingService {
    var publishCalled = false
    var lastPublishedPost: SocialMediaPost?
    var lastCredentials: PlatformCredential?
    var shouldThrow = false
    var throwError: Error = NSError(domain: "Mock", code: 1, userInfo: [NSLocalizedDescriptionKey: "Network error"])

    func publish(post: SocialMediaPost, credentials: PlatformCredential) async throws -> PublicationResult {
        publishCalled = true
        lastPublishedPost = post
        lastCredentials = credentials
        print("Mock Facebook Publisher: Publishing post '\(post.title)' with credentials")
        if shouldThrow {
            throw throwError
           }
        return PublicationResult(platform: .facebook, post: post, status: .published, postURL: "https://www.facebook.com/posts/mock123")
       }
}

@MainActor
class MockTelegramPublisher: PublishingService {
    var publishCalled = false
    var lastPublishedPost: SocialMediaPost?
    var shouldFail = false

    func publish(post: SocialMediaPost, credentials: PlatformCredential) async throws -> PublicationResult {
        publishCalled = true
        lastPublishedPost = post
        if shouldFail {
            return PublicationResult(platform: .telegram, post: post, status: .failed, error: "Mock Telegram failed")
           }
        return PublicationResult(platform: .telegram, post: post, status: .published, postURL: "https://t.me/mock/123")
       }
}

// MARK: - SocialMediaPublisherTests

@MainActor
struct SocialMediaPublisherTests {

    private func setupPublisherWithCredentials() -> SocialMediaPublisher {
        let publisher = SocialMediaPublisher()

          // Save PlatformCredential JSON to Keychain for each platform
        for platform in SocialPlatform.allCases {
            let credential = PlatformCredential(apiKey: "test_key_\(platform.rawValue)")
            if let data = credential.encodeToKeychainData() {
                _ = KeychainHelper.save(key: platform.keychainKey, data: data)
               }
           }

        return publisher
       }

    @Test func testPublishToSinglePlatform() async throws {
        let youtubePublisher = MockYouTubePublisher()
        let facebookPublisher = MockFacebookPublisher()

        let publisher = setupPublisherWithCredentials()
        publisher.setPublisher(.youTube, youtubePublisher)
        publisher.setPublisher(.facebook, facebookPublisher)

        let post = SocialMediaPost(title: "Test Post", content: "Test Content", selectedPlatforms: [.youTube])

        let results = try await publisher.publish(post: post)

          #expect(results.count == 1)
          #expect(results[0].platform == SocialPlatform.youTube.rawValue)
          #expect(results[0].status == .published)
          #expect(!results[0].postURL.isEmpty)
          #expect(youtubePublisher.publishCalled == true)
          #expect(youtubePublisher.lastPublishedPost?.title == post.title)
          #expect(youtubePublisher.lastCredentials?.apiKey == "test_key_YouTube")
          #expect(facebookPublisher.publishCalled == false)
      }

    @Test func testPublishToMultiplePlatforms() async throws {
        let youtubePublisher = MockYouTubePublisher()
        let facebookPublisher = MockFacebookPublisher()

        let publisher = setupPublisherWithCredentials()
        publisher.setPublisher(.youTube, youtubePublisher)
        publisher.setPublisher(.facebook, facebookPublisher)

        let post = SocialMediaPost(title: "Multi-platform Post", content: "Content", selectedPlatforms: [.youTube, .facebook])

        let results = try await publisher.publish(post: post)

          #expect(results.count == 2)
          #expect(youtubePublisher.publishCalled == true)
          #expect(facebookPublisher.publishCalled == true)
          #expect(post.publicationResults.count == 2)
      }

    @Test func testPublishToNoPlatforms() async throws {
        let youtubePublisher = MockYouTubePublisher()
        let facebookPublisher = MockFacebookPublisher()

        let publisher = setupPublisherWithCredentials()
        publisher.setPublisher(.youTube, youtubePublisher)
        publisher.setPublisher(.facebook, facebookPublisher)

        let post = SocialMediaPost(title: "No Platform Post", content: "Content", selectedPlatforms: [])

        let results = try await publisher.publish(post: post)

          #expect(results.count == 0)
          #expect(youtubePublisher.publishCalled == false)
          #expect(facebookPublisher.publishCalled == false)
      }

    @Test func testPublishMissingCredentials() async throws {
        let youtubePublisher = MockYouTubePublisher()
        let publisher = setupPublisherWithCredentials()
        publisher.setPublisher(.youTube, youtubePublisher)
           // Remove YouTube credentials
        KeychainHelper.delete(key: SocialPlatform.youTube.keychainKey)

        let post = SocialMediaPost(title: "Unconfigured Platform Post", content: "Content", selectedPlatforms: [.youTube])

        let results = try await publisher.publish(post: post)

          #expect(results.count == 1)
          #expect(results[0].status == .failed)
          #expect(results[0].error.contains("No credentials"))
          #expect(youtubePublisher.publishCalled == false)
      }

    @Test func testPublishPartialFailure() async throws {
        let youtubePublisher = MockYouTubePublisher()
        let facebookPublisher = MockFacebookPublisher()
        facebookPublisher.shouldThrow = true

        let publisher = setupPublisherWithCredentials()
        publisher.setPublisher(.youTube, youtubePublisher)
        publisher.setPublisher(.facebook, facebookPublisher)

        let post = SocialMediaPost(title: "Partial Failure Post", content: "Content", selectedPlatforms: [.youTube, .facebook])

        let results = try await publisher.publish(post: post)

          #expect(results.count == 2)
          let youtubeResult = results.first(where: { $0.platform == SocialPlatform.youTube.rawValue })
          let facebookResult = results.first(where: { $0.platform == SocialPlatform.facebook.rawValue })
          #expect(youtubeResult?.status == .published)
          #expect(facebookResult?.status == .failed)
          #expect(post.hasFailures == true)
          #expect(post.publishedPlatforms.count == 1)
      }
}

// MARK: - RetryPolicyTests

@MainActor
struct RetryPolicyTests {

    @Test func testStandardPolicyHasCorrectRetries() {
        let policy = RetryPolicy.standard
          #expect(policy.maxAttempts == 3)
          #expect(policy.delaySeconds == 1.0)
          #expect(policy.backoffMultiplier == 2.0)
      }

    @Test func testStandardPolicyDelays() {
        let policy = RetryPolicy.standard
          #expect(policy.delay(forAttempt: 1) == 1.0)
          #expect(policy.delay(forAttempt: 2) == 2.0)
          #expect(policy.delay(forAttempt: 3) == 4.0)
      }

    @Test func testAsyncPollingPolicyHasCorrectRetries() {
        let policy = RetryPolicy.asyncPolling
          #expect(policy.maxAttempts == 10)
          #expect(policy.delaySeconds == 5.0)
          #expect(policy.backoffMultiplier == 1.5)
      }

    @Test func testIsRetryableNetworkErrors() {
          #expect(RetryPolicy.isRetryable(NSError(domain: NSURLErrorDomain, code: NSURLErrorNetworkConnectionLost, userInfo: nil)))
          #expect(RetryPolicy.isRetryable(NSError(domain: NSURLErrorDomain, code: NSURLErrorNotConnectedToInternet, userInfo: nil)))
          #expect(RetryPolicy.isRetryable(NSError(domain: NSURLErrorDomain, code: NSURLErrorTimedOut, userInfo: nil)))
          #expect(RetryPolicy.isRetryable(NSError(domain: NSURLErrorDomain, code: NSURLErrorCannotConnectToHost, userInfo: nil)))
      }

@Test func testIsRetryableHTTPStatusCodes() {
         #expect(RetryPolicy.isRetryable(NSError(domain: "TestAPIError", code: 429, userInfo: ["responseCode": 429])))
         #expect(RetryPolicy.isRetryable(NSError(domain: "TestAPIError", code: 500, userInfo: ["responseCode": 500])))
         #expect(RetryPolicy.isRetryable(NSError(domain: "TestAPIError", code: 503, userInfo: ["responseCode": 503])))
     }


@Test func testIsNotRetryableAuthErrors() {
          #expect(!RetryPolicy.isRetryable(NSError(domain: "test", code: 401, userInfo: [NSLocalizedDescriptionKey: "Unauthorized"])))
          #expect(!RetryPolicy.isRetryable(NSError(domain: "test", code: 403, userInfo: [NSLocalizedDescriptionKey: "Forbidden"])))
          #expect(!RetryPolicy.isRetryable(NSError(domain: "test", code: 404, userInfo: [NSLocalizedDescriptionKey: "Not found"])))
      }
}


// MARK: - PublicationResultTests

@MainActor
struct PublicationResultTests {

    @Test func testPublicationResultPublishedStatus() {
        let post = SocialMediaPost(title: "Test", content: "Content")
        let result = PublicationResult(
            platform: .facebook,
            post: post,
            status: .published,
            postURL: "https://example.com/123",
            publishedAt: .now,
            attempts: 1)

           #expect(result.platform == SocialPlatform.facebook.rawValue)
           #expect(result.status == .published)
           #expect(result.postURL == "https://example.com/123")
           #expect(result.error.isEmpty)
           #expect(result.publishedAt != nil)
           #expect(result.attempts == 1)
       }

    @Test func testPublicationResultFailedStatus() {
        let post = SocialMediaPost(title: "Test", content: "Content")
        let result = PublicationResult(platform: .x, post: post, status: .failed, error: "Auth failed")

           #expect(result.platform == SocialPlatform.x.rawValue)
           #expect(result.status == .failed)
           #expect(result.error == "Auth failed")
       }

    @Test func testSocialMediaPostPublishedPlatforms() {
        let post = SocialMediaPost(title: "Test", content: "Content")
        let r1 = PublicationResult(platform: .facebook, post: post, status: .published)
        let r2 = PublicationResult(platform: .x, post: post, status: .published)
        let r3 = PublicationResult(platform: .instagram, post: post, status: .failed)
        post.publicationResults.append(r1)
        post.publicationResults.append(r2)
        post.publicationResults.append(r3)

           #expect(post.publishedPlatforms.count == 2)
           #expect(post.publishedPlatforms.contains(.facebook))
           #expect(post.publishedPlatforms.contains(.x))
       }

    @Test func testSocialMediaPostHasFailures() {
        let post = SocialMediaPost(title: "Test", content: "Content")
        let r1 = PublicationResult(platform: .facebook, post: post, status: .published)
        let r2 = PublicationResult(platform: .x, post: post, status: .failed)
        post.publicationResults.append(r1)
        post.publicationResults.append(r2)

           #expect(post.hasFailures == true)
       }

    @Test func testSocialMediaPostNoFailures() {
        let post = SocialMediaPost(title: "Test", content: "Content")
        let r1 = PublicationResult(platform: .facebook, post: post, status: .published)
        let r2 = PublicationResult(platform: .x, post: post, status: .published)
        post.publicationResults.append(r1)
        post.publicationResults.append(r2)

           #expect(post.hasFailures == false)
       }
}


//
//  RetryPolicy.swift
//  SocialMediaManager
//
//  Created by D on 2026-05-12.
//

import Foundation
import os

private let _retryLogger = Logger(subsystem: "com.socialmediamanager", category: "RetryPolicy")

// MARK: - RetryPolicy

/// Defines retryable errors and timing strategy for publish attempts.
struct RetryPolicy {
    let maxAttempts: Int
    let delaySeconds: Double
    let backoffMultiplier: Double

    static let standard = RetryPolicy(maxAttempts: 3, delaySeconds: 1.0, backoffMultiplier: 2.0)
    static let aggressive = RetryPolicy(maxAttempts: 5, delaySeconds: 2.0, backoffMultiplier: 2.0)
    static let asyncPolling = RetryPolicy(maxAttempts: 10, delaySeconds: 5.0, backoffMultiplier: 1.5)

    private init(maxAttempts: Int, delaySeconds: Double, backoffMultiplier: Double) {
        self.maxAttempts = maxAttempts
        self.delaySeconds = delaySeconds
        self.backoffMultiplier = backoffMultiplier
     }

    /// Returns the delay for a given attempt number (1-indexed).
    func delay(forAttempt attempt: Int) -> Double {
        let adjustedAttempt = max(attempt - 1, 0)
        return delaySeconds * pow(backoffMultiplier, Double(adjustedAttempt))
     }

    /// Returns true if the error is retryable (network errors, 429, 5xx).
    static func isRetryable(_ error: Error) -> Bool {
        let nsError = error as NSError

         // URLSession network errors are always retryable
        let networkErrorCodes: [Int] = [
            NSURLErrorNetworkConnectionLost,
            NSURLErrorNotConnectedToInternet,
            NSURLErrorTimedOut,
            NSURLErrorCannotConnectToHost,
          ]
        if networkErrorCodes.contains(nsError.code) {
            return true
          }

         // API errors with retryable status codes
        if let responseCode = nsError.userInfo["responseCode"] as? Int {
            return responseCode == 429 || (500..<600).contains(responseCode)
          }

        return false
     }
}

// MARK: - publishWithRetry

/// Runs the publish closure with retry logic. Returns a PublicationResult.
@MainActor
func publishWithRetry(
    platform: SocialPlatform,
    post: SocialMediaPost,
    credentials: PlatformCredential,
    policy: RetryPolicy,
    publishFn: @escaping () async throws -> (String, String?) // (status, url)
) async throws -> PublicationResult {
    enum LocalError: Error, LocalizedError {
        case unknown
        var errorDescription: String? { "Unknown error" }
     }
    var lastError: Error = LocalError.unknown
    var attempts = 0

    for attempt in 1...policy.maxAttempts {
        attempts = attempt
        do {
            let (status, url) = try await publishFn()
            return PublicationResult(
                platform: platform,
                post: post,
                status: status == "published" ? .published : .failed,
                postURL: url ?? "",
                error: status == "published" ? "" : "Publishing failed",
                publishedAt: Date.now,
                attempts: attempt
              )
          } catch {
            lastError = error
            if !RetryPolicy.isRetryable(error) || attempt == policy.maxAttempts {
                break
              }
            let delay = policy.delay(forAttempt: attempt)
            _retryLogger.info("Retry \(platform.rawValue) publish attempt \(attempt)/\(policy.maxAttempts) after \(delay)s: \(error.localizedDescription)")
            do {
                try await Task.sleep(for: .seconds(delay))
                } catch {
                if error is CancellationError {
                    break
                    }
                 throw error
                 }
            }
        }

    return PublicationResult(
        platform: platform,
        post: post,
        status: .failed,
        error: "\(lastError.localizedDescription) (attempted \(attempts) times)",
        publishedAt: Date.now,
        attempts: attempts
        )
}

// MARK: - pollForCompletion

/// Polls the platform for publish status until complete or max attempts reached.
@MainActor
func pollForCompletion(
    platform: SocialPlatform,
    itemId: String,
    post: SocialMediaPost,
    credentials: PlatformCredential,
    policy: RetryPolicy,
    pollFn: @escaping () async throws -> (isComplete: Bool, postURL: String?)
) async throws -> PublicationResult {
    for attempt in 1...policy.maxAttempts {
        do {
            let (isComplete, url) = try await pollFn()
            if isComplete {
                return PublicationResult(
                    platform: platform,
                    post: post,
                    status: .published,
                    postURL: url ?? "",
                    error: "",
                    publishedAt: Date.now,
                    attempts: attempt
                  )
               }
            if attempt == policy.maxAttempts {
                return PublicationResult(
                    platform: platform,
                    post: post,
                    status: .failed,
                    error: "Publishing timed out after \(policy.maxAttempts) polls",
                    publishedAt: Date.now,
                    attempts: attempt
                )
            }
            
            let delay = policy.delay(forAttempt: attempt)
            
            do
            {
                try await Task.sleep(for: .seconds(delay))
            } catch {
                if error is CancellationError {
                    break
                }
                throw error
                
            }
             } catch {
                 if error is CancellationError {
                     throw error
                 }
            if attempt == policy.maxAttempts {
                return PublicationResult(
                    platform: platform,
                    post: post,
                    status: .failed,
                    error: "\(error.localizedDescription)",
                    publishedAt: Date.now,
                    attempts: attempt
                  )
               }
            let delay = policy.delay(forAttempt: attempt)
            do {
                try await Task.sleep(for: .seconds(delay))
              } catch {
             if error is CancellationError {
                    break
                    }
                 throw error
                }
             }
        }

    return PublicationResult(
        platform: platform,
        post: post,
        status: .failed,
        error: "Unknown polling error",
        publishedAt: Date.now,
        attempts: 0
       )
}

//
//  SocialPlatformConfigurationTests.swift
//  SocialMediaManagerTests
//
//  Created by D on 2026-12-06.
//

import Testing
import Foundation
@testable import SocialMediaManager

// MARK: - Test fixtures
//
// These fixtures are deliberately hardcoded per platform, independent of any
// production "required fields" table, so a mismatch between the two fails the tests.

/// The credential fields each platform requires, as understood by the publishers.
private let requiredFieldsByPlatform: [SocialPlatform: [String]] = [
    .youTube: ["oauthClientId", "accessToken"],
    .facebook: ["accessToken"],
    .instagram: ["apiKey", "accessToken"],
    .telegram: ["apiKey", "chatId"],
    .x: ["apiKey", "accessToken", "apiSecret", "accessSecret"],
    .tikTok: ["apiKey", "accessToken", "clientSecret"],
]

/// A fully configured credential for the given platform, matching what its publisher needs.
private func fullCredential(for platform: SocialPlatform) -> PlatformCredential {
    switch platform {
    case .youTube:
        var credential = PlatformCredential(apiKey: "")
        credential.accessToken = "yt-access-token"
        credential.extra = ["oauthClientId": "1234567890-abc123.apps.googleusercontent.com"]
        return credential
    case .facebook:
        var credential = PlatformCredential(apiKey: "")
        credential.accessToken = "fb-page-token"
        return credential
    case .instagram:
        var credential = PlatformCredential(apiKey: "ig-app-id")
        credential.accessToken = "ig-user-token"
        return credential
    case .telegram:
        var credential = PlatformCredential(apiKey: "tg-bot-token")
        credential.extra = ["chatId": "123456789"]
        return credential
    case .x:
        var credential = PlatformCredential(apiKey: "x-api-key")
        credential.accessToken = "x-access-token"
        credential.extra = ["apiSecret": "x-api-secret", "accessSecret": "x-access-secret"]
        return credential
    case .tikTok:
        var credential = PlatformCredential(apiKey: "tt-client-key")
        credential.accessToken = "tt-access-token"
        credential.extra = ["clientSecret": "tt-client-secret"]
        return credential
    }
}

/// Returns a copy of `credential` with the named field blanked out.
/// Field names match `requiredFieldsByPlatform`.
private func clearing(field: String, in credential: PlatformCredential) -> PlatformCredential {
    var copy = credential
    switch field {
    case "apiKey":
        copy.apiKey = ""
    case "accessToken":
        copy.accessToken = ""
    default:
        copy.extra?[field] = ""
    }
    return copy
}

// MARK: - Tests

struct SocialPlatformConfigurationTests {

    // MARK: isConfigured(with:)

    @Test(arguments: SocialPlatform.allCases)
    func isConfigured_isTrue_whenAllRequiredFieldsAreSet(platform: SocialPlatform) {
        #expect(platform.isConfigured(with: fullCredential(for: platform)) == true)
    }

    @Test(arguments: SocialPlatform.allCases)
    func isConfigured_isFalse_whenAnyRequiredFieldIsMissing(platform: SocialPlatform) {
        let full = fullCredential(for: platform)
        guard let fields = requiredFieldsByPlatform[platform] else {
            Issue.record("No required-fields fixture for \(platform.rawValue)")
            return
        }
        #expect(!fields.isEmpty)
        for field in fields {
            let missing = clearing(field: field, in: full)
            #expect(platform.isConfigured(with: missing) == false,
                    "\(platform.rawValue) should not be configured when \(field) is missing")
        }
    }

    @Test(arguments: SocialPlatform.allCases)
    func isConfigured_isFalse_forEmptyCredential(platform: SocialPlatform) {
        #expect(platform.isConfigured(with: PlatformCredential(apiKey: "")) == false)
    }

    @Test(arguments: SocialPlatform.allCases)
    func isConfigured_isFalse_whenRequiredFieldsAreWhitespaceOnly(platform: SocialPlatform) {
        var credential = fullCredential(for: platform)
        credential.apiKey = "   "
        credential.accessToken = "\t\n "
        credential.extra = ["chatId": "  ", "apiSecret": " ", "accessSecret": " ", "clientSecret": " "]
        #expect(platform.isConfigured(with: credential) == false)
    }

    @Test
    func isConfigured_isFalse_forYouTube_clientIDWithoutConnection() {
        var credential = PlatformCredential(apiKey: "")
        credential.extra = ["oauthClientId": "1234567890-abc123.apps.googleusercontent.com"]
        #expect(SocialPlatform.youTube.isConfigured(with: credential) == false,
                "A client ID alone shouldn't make YouTube available; the account must be connected")
        credential.accessToken = "yt-access-token"
        #expect(SocialPlatform.youTube.isConfigured(with: credential) == true)
    }

    // MARK: configuredPlatforms(credentialDataLoader:)

    @Test
    func configuredPlatforms_returnsOnlyConfiguredPlatformsInAllCasesOrder() {
        let configured: Set<SocialPlatform> = [.youTube, .telegram]
        let loader = makeLoader(configuredPlatforms: configured)

        let result = SocialPlatform.configuredPlatforms(credentialDataLoader: loader)

        #expect(result == SocialPlatform.allCases.filter { configured.contains($0) })
    }

    @Test
    func configuredPlatforms_returnsEmpty_whenNoCredentialsExist() {
        let result = SocialPlatform.configuredPlatforms(credentialDataLoader: { _ in nil })
        #expect(result.isEmpty)
    }

    @Test
    func configuredPlatforms_skipsPartiallyConfiguredPlatforms() {
        // Telegram with only a bot token (no chat ID) must not count as configured.
        let partial = PlatformCredential(apiKey: "tg-bot-token")
        let loader: (String) -> Data? = { key in
            key == SocialPlatform.telegram.keychainKey ? partial.encodeToKeychainData() : nil
        }

        let result = SocialPlatform.configuredPlatforms(credentialDataLoader: loader)

        #expect(result.isEmpty)
    }

    @Test
    func configuredPlatforms_skipsUndecodableCredentialData() {
        let loader: (String) -> Data? = { key in
            key == SocialPlatform.youTube.keychainKey ? Data("not-json".utf8) : nil
        }

        let result = SocialPlatform.configuredPlatforms(credentialDataLoader: loader)

        #expect(result.isEmpty)
    }

    /// Builds a credential loader that reports the given platforms as fully configured.
    private func makeLoader(configuredPlatforms: Set<SocialPlatform>) -> (String) -> Data? {
        let dataByPlatform = Dictionary(uniqueKeysWithValues: configuredPlatforms.map { platform in
            (platform, fullCredential(for: platform).encodeToKeychainData()!)
        })
        return { key in
            for platform in configuredPlatforms where platform.keychainKey == key {
                return dataByPlatform[platform]
            }
            return nil
        }
    }
}
//
//  InstagramHostingConfigTests.swift
//  SocialMediaManagerTests
//
//  Created by D on 2026-12-06.
//

import Foundation
import Testing
@testable import SocialMediaManager

struct InstagramHostingConfigTests {
    private func credential(extra: [String: String]) -> PlatformCredential {
        var credential = PlatformCredential(apiKey: "")
        credential.extra = extra
        return credential
    }

    @Test func validate_isNilWhenNoFieldsSet() {
        #expect(InstagramHostingConfig.validate(credential(extra: [:])) == nil)
        #expect(InstagramHostingConfig.resolve(credential(extra: [:])) == nil)
    }

    @Test func validate_flagsPartialConfiguration() {
        let extra = ["s3ApiEndpoint": "https://example.com", "s3Bucket": "photos"]
        #expect(InstagramHostingConfig.validate(credential(extra: extra)) == .incompleteFields)
    }

    @Test func validate_flagsTemplateWithoutKeyPlaceholder() {
        let extra = [
            "s3ApiEndpoint": "https://example.com", "s3Region": "us-east-1", "s3Bucket": "photos",
            "s3AccessKeyId": "AK", "s3SecretAccessKey": "SK",
            "s3PublicUrlBase": "https://example.com/photos/",
        ]
        #expect(InstagramHostingConfig.validate(credential(extra: extra)) == .templateMissingKeyPlaceholder)
    }

    @Test func validate_rejectsNonHTTPSApiEndpoint() {
        let extra = [
            "s3ApiEndpoint": "http://example.com", "s3Region": "us-east-1", "s3Bucket": "photos",
            "s3AccessKeyId": "AK", "s3SecretAccessKey": "SK",
            "s3PublicUrlBase": "https://cdn.example.com/{key}",
        ]
        #expect(InstagramHostingConfig.validate(credential(extra: extra)) == .insecureURL)
    }

    @Test func validate_rejectsNonHTTPSPublicURLBase() {
        let extra = [
            "s3ApiEndpoint": "https://example.com", "s3Region": "us-east-1", "s3Bucket": "photos",
            "s3AccessKeyId": "AK", "s3SecretAccessKey": "SK",
            "s3PublicUrlBase": "http://cdn.example.com/{key}",
        ]
        #expect(InstagramHostingConfig.validate(credential(extra: extra)) == .insecureURL)
    }

    @Test func validate_acceptsHTTPSUrls() {
        let extra = [
            "s3ApiEndpoint": "https://example.com", "s3Region": "us-east-1", "s3Bucket": "photos",
            "s3AccessKeyId": "AK", "s3SecretAccessKey": "SK",
            "s3PublicUrlBase": "https://cdn.example.com/photos/{key}",
        ]
        #expect(InstagramHostingConfig.validate(credential(extra: extra)) == nil)
    }

    @Test func validate_completeHTTPSConfigRemainsValid() {
        let extra = [
            "s3ApiEndpoint": "HTTPS://Example.com", "s3Region": "us-east-1", "s3Bucket": "photos",
            "s3AccessKeyId": "AK", "s3SecretAccessKey": "SK",
            "s3PublicUrlBase": "HTTPS://cdn.example.com/photos/{key}",
        ]
        #expect(InstagramHostingConfig.validate(credential(extra: extra)) == nil)
    }

    @Test func resolve_rendersURLsFromTemplate() throws {
        let extra = [
            "s3ApiEndpoint": "https://example.com", "s3Region": "us-east-1", "s3Bucket": "photos",
            "s3AccessKeyId": "AK", "s3SecretAccessKey": "SK",
            "s3PublicUrlBase": "https://cdn.example.com/{key}",
        ]
        let config = try #require(InstagramHostingConfig.resolve(credential(extra: extra)))
        #expect(config.objectURL(for: "k1") == URL(string: "https://example.com/photos/k1"))
        #expect(config.publicURL(for: "k1") == URL(string: "https://cdn.example.com/k1"))
        #expect(config.key(forPublicURL: URL(string: "https://cdn.example.com/k1")!) == "k1")
    }

    @Test func resolve_isNilForWhitespaceOnlyFields() {
        let extra = ["s3ApiEndpoint": "   ", "s3Region": "", "s3Bucket": " ",
                     "s3AccessKeyId": "", "s3SecretAccessKey": "  ", "s3PublicUrlBase": " "]
        #expect(InstagramHostingConfig.validate(credential(extra: extra)) == nil)
    }
}
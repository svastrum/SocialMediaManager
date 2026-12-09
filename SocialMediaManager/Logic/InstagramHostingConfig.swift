//
//  InstagramHostingConfig.swift
//  SocialMediaManager
//
//  Created by D on 2026-12-06.
//

import Foundation

enum HostingIssue: Equatable, Sendable {
    case incompleteFields
    case templateMissingKeyPlaceholder
    case insecureURL
}

/// S3-compatible bucket configuration for Instagram's public-URL media requirement.
/// Stored in the Instagram credential's `extra` dictionary; all-or-nothing per group.
struct InstagramHostingConfig: Equatable, Sendable {
    var apiEndpoint: String
    var region: String
    var bucket: String
    var accessKeyID: String
    var secretAccessKey: String
    var publicURLBase: String

    static let fieldKeys = [
        "s3ApiEndpoint", "s3Region", "s3Bucket",
        "s3AccessKeyId", "s3SecretAccessKey", "s3PublicUrlBase",
    ]

    static func values(_ credential: PlatformCredential) -> [String] {
        let extra = credential.extra ?? [:]
        return fieldKeys.map {
            (extra[$0] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }

    static func validate(_ credential: PlatformCredential) -> HostingIssue? {
        let values = values(credential)
        if values.allSatisfy(\.isEmpty) { return nil }
        if values.contains(where: \.isEmpty) { return .incompleteFields }
        if !values[5].contains("{key}") { return .templateMissingKeyPlaceholder }
        // Instagram requires publicly reachable media URLs; reject plaintext HTTP endpoints.
        if !Self.isHTTPS(values[0]) || !Self.isHTTPS(values[5]) { return .insecureURL }
        return nil
    }

    private static func isHTTPS(_ value: String) -> Bool {
        value.trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .hasPrefix("https://")
    }

    static func resolve(_ credential: PlatformCredential) -> InstagramHostingConfig? {
        guard validate(credential) == nil else { return nil }
        let values = values(credential)
        if values.allSatisfy(\.isEmpty) { return nil }
        return InstagramHostingConfig(
            apiEndpoint: values[0], region: values[1], bucket: values[2],
            accessKeyID: values[3], secretAccessKey: values[4], publicURLBase: values[5])
    }

    func objectURL(for key: String) -> URL? {
        var endpoint = apiEndpoint
        if endpoint.hasSuffix("/") { endpoint.removeLast() }
        return URL(string: "\(endpoint)/\(bucket)/\(key)")
    }

    func publicURL(for key: String) -> URL? {
        var base = publicURLBase
        if base.hasSuffix("/") { base.removeLast() }
        return URL(string: base.replacingOccurrences(of: "{key}", with: key))
    }

    func key(forPublicURL url: URL) -> String? {
        let base = publicURLBase
            .replacingOccurrences(of: "{key}", with: "")
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard url.absoluteString.hasPrefix(base + "/") else { return nil }
        return String(url.absoluteString.dropFirst(base.count + 1))
    }
}
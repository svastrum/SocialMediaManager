//
//  PlatformPublishSelection.swift
//  SocialMediaManager
//
//  Created by D on 2026-12-06.
//

import Foundation

/// Per-platform publish choices the user made for a post (format, visibility).
/// Value data stored as a Codable blob on the post; absent = smart defaults apply.
struct PlatformPublishSelection: Codable, Equatable, Sendable {
    var format: PublishFormat?
    var visibility: Visibility?

    static func decodeStore(_ data: Data) -> [SocialPlatform: PlatformPublishSelection] {
        guard let dict = try? JSONDecoder().decode([String: PlatformPublishSelection].self, from: data) else {
            return [:]
        }
        var result: [SocialPlatform: PlatformPublishSelection] = [:]
        for (key, value) in dict {
            if let platform = SocialPlatform(rawValue: key) {
                result[platform] = value
            }
        }
        return result
    }
}
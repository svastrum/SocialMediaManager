//
//  SocialPost.swift
//  SocialMediaManager
//
//  Created by D on 2025-11-16.
//

import Foundation
import SwiftData
import SwiftUI

@Model
public class SocialMediaPost {
    public var id: UUID = UUID()
    public var title: String
    public var content: String
    public var timestamp: Date = Date()
    /// True until the post is published (or a publish is attempted). Additive attribute —
    /// SwiftData lightweight migration defaults it to false for existing rows.
    public var isDraft: Bool = false
    public var selectedPlatformsRaw: [String] = []

     @Relationship(deleteRule: .cascade)
    public var mediaItems: [MediaItem] = []

    @Relationship(deleteRule: .cascade)
    public var publicationResults: [PublicationResult] = []

    public var publishedPlatforms: [SocialPlatform] {
        publicationResults
              .filter { $0.status == .published }
              .compactMap { SocialPlatform.init(rawValue: $0.platform) }
      }

    public var hasFailures: Bool {
        publicationResults.contains { $0.status == .failed }
       }

    public var selectedPlatforms: [SocialPlatform] {
        get { selectedPlatformsRaw.compactMap(SocialPlatform.init(rawValue:)) }
        set { selectedPlatformsRaw = newValue.map { $0.rawValue } }
      }

    /// Codable blob of per-platform publish selections; see PlatformPublishSelection.
    var publishOptionsData: Data?

    var publishOptions: [SocialPlatform: PlatformPublishSelection] {
        guard let publishOptionsData else { return [:] }
        return PlatformPublishSelection.decodeStore(publishOptionsData)
    }

    func selection(for platform: SocialPlatform) -> PlatformPublishSelection? {
        publishOptions[platform]
    }

    func setSelection(_ selection: PlatformPublishSelection?, for platform: SocialPlatform) {
        var store = publishOptions
        if let selection {
            store[platform] = selection
        } else {
            store[platform] = nil
        }
        if store.isEmpty {
            publishOptionsData = nil
        } else {
            var dict: [String: PlatformPublishSelection] = [:]
            for (platform, selection) in store { dict[platform.rawValue] = selection }
            publishOptionsData = try? JSONEncoder().encode(dict)
        }
    }

    public init(id: UUID = UUID(), title: String, content: String, timestamp: Date = Date.now, mediaItems: [MediaItem] = [], selectedPlatforms: [SocialPlatform] = []) {
        self.id = id
        self.title = title
        self.content = content
        self.timestamp = timestamp
        self.mediaItems = mediaItems
        self.selectedPlatformsRaw = selectedPlatforms.map { $0.rawValue }
      }
}

extension SocialMediaPost {
    public static let sample = sampleData.first ?? sampleData[0]
    public static let longContentSample = sampleData[1]
    public static let textOnlySample = sampleData[1]
    public static let noContentSample = sampleData[3]

    public static let sampleData: [SocialMediaPost] = [
         SocialMediaPost(title: "First post title", content: "This is a first post content...", mediaItems: [], selectedPlatforms: [.facebook]),
         SocialMediaPost(title: "Second post title - Sails", content: "This is a second post content... About sails and beatiful North Sails A2 spinnaker we got..", mediaItems: [], selectedPlatforms: [.instagram, .x]),
         SocialMediaPost(title: "Third post title", content: "This is a third post content..."),
         SocialMediaPost(title: "Fourth post title", content: "")
      ]
}

//
//  MediaItem.swift
//  SocialMediaManager
//
//  Created by D on 2025-11-20.
//

import Foundation
import SwiftData

@Model
public final class MediaItem {
    enum MediaType: Codable, CaseIterable {
        case image
        case video
    }
    
    /// File-backed storage (Application Support/media). `nil` = missing or legacy media.
    var filename: String?
    var type: MediaType
    var timestamp: Date = Date.now

    /// Video metadata captured at load time (nil for images).
    var videoDurationSeconds: Double?
    var videoWidth: Int?
    var videoHeight: Int?

    var mediaFacts: MediaFacts? {
        guard let videoDurationSeconds, let videoWidth, let videoHeight else { return nil }
        return MediaFacts(durationSeconds: videoDurationSeconds, width: videoWidth, height: videoHeight)
    }
    
    // .nullify (not .cascade): see PublicationResult.post — a child-side
    // `.cascade` created a cascade cycle with SocialMediaPost.mediaItems and
    // crashed post deletion (Task 2b).
    @Relationship(deleteRule: .nullify, inverse: \SocialMediaPost.mediaItems)
    var post: SocialMediaPost?
    
    init(filename: String?, type: MediaType) {
        self.filename = filename
        self.type = type
        self.timestamp = Date()
    }
}

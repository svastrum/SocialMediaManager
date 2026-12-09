//
//  MediaFacts.swift
//  SocialMediaManager
//
//  Created by D on 2026-12-06.
//

import AVFoundation
import Foundation

/// Duration/aspect facts about an attached video, used for format compatibility checks.
struct MediaFacts: Equatable, Sendable {
    var durationSeconds: Double
    var width: Int
    var height: Int

    var isVerticalOrSquare: Bool { width <= height }
}

protocol VideoMetadataExtracting: Sendable {
    func extract(from url: URL) async -> MediaFacts?
}

/// Extracts facts directly from a media file — no temp-file round trip.
struct AVFoundationVideoMetadataExtractor: VideoMetadataExtracting {
    func extract(from url: URL) async -> MediaFacts? {
        let asset = AVURLAsset(url: url)
        do {
            let duration = try await asset.load(.duration)
            guard duration.seconds > 0,
                  let track = try await asset.loadTracks(withMediaType: .video).first else {
                return nil
            }
            let size = try await track.load(.naturalSize)
                .applying(try await track.load(.preferredTransform))
            return MediaFacts(
                durationSeconds: duration.seconds,
                width: Int(abs(size.width)),
                height: Int(abs(size.height))
            )
        } catch {
            return nil
        }
    }
}
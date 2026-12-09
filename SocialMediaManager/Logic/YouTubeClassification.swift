//
//  YouTubeClassification.swift
//  SocialMediaManager
//
//  Created by D on 2026-12-06.
//

import Foundation

/// How YouTube will classify an attached video. Classification is automatic
/// (duration + aspect ratio); the app only predicts it — there is no API choice.
enum YouTubeClassification: Equatable, Sendable {
    case short
    case regular
}

enum YouTubeFormatPredictor {
    /// YouTube classifies vertical/square videos up to 3 minutes as Shorts.
    static let shortsMaxSeconds: Double = 180

    static func classify(_ facts: MediaFacts?) -> YouTubeClassification {
        guard let facts else { return .regular }
        return facts.isVerticalOrSquare && facts.durationSeconds <= shortsMaxSeconds
            ? .short
            : .regular
    }
}
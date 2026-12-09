//
//  YouTubeClassificationTests.swift
//  SocialMediaManagerTests
//
//  Created by D on 2026-12-06.
//

import Testing
@testable import SocialMediaManager

struct YouTubeClassificationTests {
    @Test func classify_isShortForVerticalVideoUnderThreeMinutes() {
        let facts = MediaFacts(durationSeconds: 160, width: 1080, height: 1920)
        #expect(YouTubeFormatPredictor.classify(facts) == .short)
    }

    @Test func classify_isRegularForVerticalVideoOverThreeMinutes() {
        let facts = MediaFacts(durationSeconds: 181, width: 1080, height: 1920)
        #expect(YouTubeFormatPredictor.classify(facts) == .regular)
    }

    @Test func classify_isRegularForLandscapeVideoUnderThreeMinutes() {
        let facts = MediaFacts(durationSeconds: 60, width: 1920, height: 1080)
        #expect(YouTubeFormatPredictor.classify(facts) == .regular)
    }

    @Test func classify_isShortForSquareVideo() {
        let facts = MediaFacts(durationSeconds: 30, width: 1080, height: 1080)
        #expect(YouTubeFormatPredictor.classify(facts) == .short)
    }
}
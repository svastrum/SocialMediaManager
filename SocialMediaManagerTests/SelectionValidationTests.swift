//
//  SelectionValidationTests.swift
//  SocialMediaManagerTests
//
//  Created by D on 2026-12-06.
//

import Testing
@testable import SocialMediaManager

struct SelectionValidationTests {
    @Test func validate_flagsFormatOverDurationLimit() {
        let facts = MediaFacts(durationSeconds: 120, width: 1080, height: 1920)
        let selection = PlatformPublishSelection(format: .story, visibility: nil)
        let issues = SocialPlatform.instagram.validate(selection: selection, mediaFacts: facts)
        #expect(issues == [.formatTooLong(limitSeconds: 60, actualSeconds: 120)])
    }

    @Test func validate_flagsFormatAspectMismatch() {
        let facts = MediaFacts(durationSeconds: 30, width: 1920, height: 1080)
        let selection = PlatformPublishSelection(format: .reel, visibility: nil)
        let issues = SocialPlatform.instagram.validate(selection: selection, mediaFacts: facts)
        #expect(issues == [.formatAspectMismatch(requiresVertical: true)])
    }

    @Test func validate_isEmptyForCompatibleSelection() {
        let facts = MediaFacts(durationSeconds: 30, width: 1080, height: 1920)
        let selection = PlatformPublishSelection(format: .reel, visibility: nil)
        #expect(SocialPlatform.instagram.validate(selection: selection, mediaFacts: facts).isEmpty)
    }

    @Test func validate_flagsReelWithoutVideo() {
        let selection = PlatformPublishSelection(format: .reel, visibility: nil)
        let issues = SocialPlatform.instagram.validate(selection: selection, mediaFacts: nil)
        #expect(issues.contains(.formatRequiresVideo))
    }

    @Test func validate_allowsReelWithVideo() {
        let selection = PlatformPublishSelection(format: .reel, visibility: nil)
        let facts = MediaFacts(durationSeconds: 30, width: 1080, height: 1920)
        #expect(!SocialPlatform.instagram.validate(selection: selection, mediaFacts: facts).contains(.formatRequiresVideo))
    }

    @Test func validate_ignoresFormatsWithoutLimits() {
        let facts = MediaFacts(durationSeconds: 600, width: 1920, height: 1080)
        let selection = PlatformPublishSelection(format: .video, visibility: nil)
        // Facebook .video has no formatLimits entry in increment 1.
        #expect(SocialPlatform.facebook.validate(selection: selection, mediaFacts: facts).isEmpty)
    }
}
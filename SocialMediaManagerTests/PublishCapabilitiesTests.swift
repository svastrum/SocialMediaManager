//
//  PublishCapabilitiesTests.swift
//  SocialMediaManagerTests
//
//  Created by D on 2026-12-06.
//

import Testing
@testable import SocialMediaManager

struct PublishCapabilitiesTests {
    @Test func profiles_declareFormatChoicesOnlyWhereTheApiOffersThem() {
        #expect(SocialPlatform.instagram.publishCapabilities.formats == [.reel, .story, .feedVideo])
        #expect(SocialPlatform.facebook.publishCapabilities.formats == [.reel, .video])
        #expect(SocialPlatform.youTube.publishCapabilities.formats.isEmpty)
        #expect(SocialPlatform.tikTok.publishCapabilities.formats.isEmpty)
        #expect(SocialPlatform.x.publishCapabilities.formats.isEmpty)
        #expect(SocialPlatform.telegram.publishCapabilities.formats.isEmpty)
    }

    @Test func profiles_declareVisibilityOnlyWhereSupported() {
        #expect(SocialPlatform.youTube.publishCapabilities.visibilities == [.publicVisibility, .unlisted, .privateVisibility])
        #expect(SocialPlatform.tikTok.publishCapabilities.visibilities == [.publicVisibility, .friends, .privateVisibility])
        #expect(SocialPlatform.facebook.publishCapabilities.visibilities.isEmpty)
        #expect(SocialPlatform.instagram.publishCapabilities.visibilities.isEmpty)
    }

    @Test func profiles_carryHardMediaLimits() {
        #expect(SocialPlatform.tikTok.publishCapabilities.maxVideoSeconds == 600)
        #expect(SocialPlatform.telegram.publishCapabilities.maxMediaBytes == 50 * 1024 * 1024)
        // YouTube's true hard ceilings (YouTube Help 71673, verified 2026-12-08:
        // "256 GB or 12 hours, whichever is less"). The 15-minute unverified cap is
        // account state, not platform state, so it is deliberately NOT encoded here —
        // falsely blocking a verified account would be worse than under-warning.
        #expect(SocialPlatform.youTube.publishCapabilities.maxVideoSeconds == 43200)
        #expect(SocialPlatform.youTube.publishCapabilities.maxMediaBytes == 256 * 1024 * 1024 * 1024)
    }

    @Test func mediaIssues_flagsVideoOverPlatformLimit() {
        let issues = SocialPlatform.tikTok.mediaIssues(videoDurationSeconds: 601, actualBytes: nil)
        #expect(issues == [.videoTooLong(limitSeconds: 600, actualSeconds: 601)])
    }

    @Test func mediaIssues_flagsFileOverPlatformLimit() {
        let issues = SocialPlatform.telegram.mediaIssues(videoDurationSeconds: nil, actualBytes: 51 * 1024 * 1024)
        #expect(issues == [.mediaTooLarge(limitBytes: 50 * 1024 * 1024, actualBytes: 51 * 1024 * 1024)])
    }

    @Test func mediaIssues_flagsYouTubeOverHardCeilings() {
        let tooLong = SocialPlatform.youTube.mediaIssues(videoDurationSeconds: 43201, actualBytes: nil)
        #expect(tooLong == [.videoTooLong(limitSeconds: 43200, actualSeconds: 43201)])
        let tooBig = SocialPlatform.youTube.mediaIssues(
            videoDurationSeconds: nil, actualBytes: 256 * 1024 * 1024 * 1024 + 1)
        #expect(tooBig == [.mediaTooLarge(limitBytes: 256 * 1024 * 1024 * 1024,
                                            actualBytes: 256 * 1024 * 1024 * 1024 + 1)])
    }

    @Test func mediaIssues_isEmptyWithinLimits() {
        #expect(SocialPlatform.tikTok.mediaIssues(videoDurationSeconds: 600, actualBytes: nil).isEmpty)
        #expect(SocialPlatform.telegram.mediaIssues(videoDurationSeconds: nil, actualBytes: 1024).isEmpty)
        #expect(SocialPlatform.youTube.mediaIssues(videoDurationSeconds: 3600, actualBytes: nil).isEmpty)
    }
}
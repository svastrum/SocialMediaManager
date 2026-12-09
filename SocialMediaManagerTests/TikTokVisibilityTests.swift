//
//  TikTokVisibilityTests.swift
//  SocialMediaManagerTests
//
//  Created by D on 2026-12-06.
//

import Testing
@testable import SocialMediaManager

@MainActor
struct TikTokVisibilityTests {
    @Test func privacyLevel_mapsAllVisibilities() {
        #expect(TikTokPublisher.privacyLevel(for: .publicVisibility) == "PUBLIC_TO_EVERYONE")
        #expect(TikTokPublisher.privacyLevel(for: .friends) == "MUTUAL_FOLLOW_FRIENDS")
        #expect(TikTokPublisher.privacyLevel(for: .privateVisibility) == "SELF_ONLY")
    }

    @Test func privacyLevel_fallsBackToPrivateForUnlisted() {
        // TikTok has no unlisted audience; the closest honest value is private.
        #expect(TikTokPublisher.privacyLevel(for: .unlisted) == "SELF_ONLY")
    }
}
//
//  SupportedOptionsTests.swift
//  SocialMediaManagerTests
//
//  Created by D on 2026-12-06.
//

import Testing
@testable import SocialMediaManager

@MainActor
struct SupportedOptionsTests {
    @Test func supportedOptions_declaresVisibilityForTikTokAndYouTubeAndFormatForInstagram() {
        let publisher = SocialMediaPublisher()
        #expect(publisher.supportedOptions(for: .tikTok) == [.visibility])
        // YouTube declares a visibility option since the OAuth rework (increment 4).
        #expect(publisher.supportedOptions(for: .youTube) == [.visibility])
        #expect(publisher.supportedOptions(for: .facebook).isEmpty)
        // Instagram declares format options (Reels/Story/Feed video) since the login rework.
        #expect(publisher.supportedOptions(for: .instagram) == [.format])
        #expect(publisher.supportedOptions(for: .x).isEmpty)
        #expect(publisher.supportedOptions(for: .telegram).isEmpty)
    }
}
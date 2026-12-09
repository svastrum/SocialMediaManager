//
//  CharacterCounterTests.swift
//  SocialMediaManagerTests
//
//  Created by D on 2026-12-08.
//

import Testing
@testable import SocialMediaManager

/// Accessibility audit A7: character-counter overflow must be signalled explicitly
/// (marker + VoiceOver label), not by color alone. Overflow stays allowed — the Post
/// button is NOT gated (6b spec decision 4, kept per user decision 2026-12-08).
struct CharacterCounterTests {

    @Test func overLimitIsStrictlyAbove() {
        #expect(CharacterCounter.isOverLimit(count: 4001, limit: 4000) == true)
        #expect(CharacterCounter.isOverLimit(count: 4000, limit: 4000) == false)
        #expect(CharacterCounter.isOverLimit(count: 10, limit: 4000) == false)
    }

    @Test func voiceOverLabelStatesOverLimit() {
        let label = CharacterCounter.voiceOverLabel(count: 4001, limit: 4000)
        #expect(label.contains("4,001"))
        #expect(label.contains("4,000"))
        #expect(label.contains("over limit"))
    }

    @Test func voiceOverLabelWithinLimitMatchesTheUIProbeContract() {
        // Pinned exactly: testContentEditorTypingUpdatesCounter matches this string.
        let label = CharacterCounter.voiceOverLabel(count: 5, limit: 4000)
        #expect(label == "5 of 4,000 characters")
    }
}
//
//  ContrastRatioTests.swift
//  SocialMediaManagerTests
//
//  Created by D on 2026-12-09.
//

import Testing
@testable import SocialMediaManager

/// Accessibility audit A9: white text on the ember hexagon fill computed ~2.6:1 —
/// below even the 3:1 large-text threshold. emberDark (sRGB #B35400) restores
/// ≥ 4.5:1. The RGB values pinned here MUST mirror EmberDark.colorset / Ember.colorset.
struct ContrastRatioTests {

    @Test func ratioSanityBlackWhite() {
        #expect(abs(ContrastRatio.ratio(BrandPalette.black, BrandPalette.white) - 21.0) < 0.01)
    }

    @Test func emberDarkWithWhiteMeetsThe45to1Floor() {
        let ratio = ContrastRatio.ratio(BrandPalette.emberDark, BrandPalette.white)
        #expect(ratio >= 4.5, "emberDark/white contrast \(ratio) below 4.5:1")
    }

    @Test func originalEmberWithWhiteFailsEvenLargeText() {
        // The pre-A9 fill — documents the audited failure (~2.6:1).
        let ratio = ContrastRatio.ratio(BrandPalette.ember, BrandPalette.white)
        #expect(ratio < 3.0, "expected the original ember to fail 3:1, got \(ratio)")
    }
}
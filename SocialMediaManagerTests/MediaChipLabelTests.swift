//
//  MediaChipLabelTests.swift
//  SocialMediaManagerTests
//
//  Created by D on 2026-12-09.
//

import Testing
@testable import SocialMediaManager

/// Accessibility audit A3-3: each media chip announces its position in the strip
/// ("Photo 1 of 3") so VoiceOver users know what the remove button acts on.
struct MediaChipLabelTests {

    @Test func photoChipCountsFromOne() {
        #expect(MediaChipLabel.text(for: .image, index: 0, total: 3) == "Photo 1 of 3")
        #expect(MediaChipLabel.text(for: .image, index: 2, total: 3) == "Photo 3 of 3")
    }

    @Test func videoChipCountsFromOne() {
        #expect(MediaChipLabel.text(for: .video, index: 0, total: 1) == "Video 1 of 1")
        #expect(MediaChipLabel.text(for: .video, index: 1, total: 4) == "Video 2 of 4")
    }
}
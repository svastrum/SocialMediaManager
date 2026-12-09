//
//  PostListLayoutTests.swift
//  SocialMediaManagerTests
//
//  Created by D on 2026-12-08.
//

import SwiftUI
import Testing
@testable import SocialMediaManager

/// Accessibility audit A6: hexagon tiles clip/occlude at large Dynamic Type sizes.
/// User decision 2026-12-08: standard labeled list rows at .accessibility3 and
/// above; hexagons remain as visual enrichment at normal text sizes.
struct PostListLayoutTests {

    @Test func listRowsActivateAtAccessibilityThree() {
        #expect(PostListLayout.usesListRows(for: .medium) == false)
        #expect(PostListLayout.usesListRows(for: .xxLarge) == false)
        #expect(PostListLayout.usesListRows(for: .xxxLarge) == false)
        #expect(PostListLayout.usesListRows(for: .accessibility1) == false)
        #expect(PostListLayout.usesListRows(for: .accessibility2) == false)
        #expect(PostListLayout.usesListRows(for: .accessibility3) == true)
        #expect(PostListLayout.usesListRows(for: .accessibility5) == true)
    }
}
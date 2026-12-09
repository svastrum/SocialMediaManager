//
//  PlatformHelpContentTests.swift
//  SocialMediaManagerTests
//
//  Created by D on 2026-12-06.
//

import Testing
import Foundation
@testable import SocialMediaManager

struct PlatformHelpContentTests {

    @Test(arguments: SocialPlatform.allCases)
    func content_isComplete_forEveryPlatform(platform: SocialPlatform) {
        let content = PlatformHelpContent.content(for: platform)

        #expect(!content.title.isEmpty)
        #expect(!content.introduction.isEmpty)
        #expect(!content.steps.isEmpty)
        #expect(content.steps.allSatisfy { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty })
        #expect(!content.portalLinkLabel.isEmpty)
    }

    @Test(arguments: SocialPlatform.allCases)
    func content_portalURL_isValidHTTPsURL(platform: SocialPlatform) {
        let content = PlatformHelpContent.content(for: platform)
        let scheme = content.portalURL.scheme?.lowercased()
        #expect(scheme == "https")
    }
}
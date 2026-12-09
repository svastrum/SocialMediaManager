//
//  PlatformPublishSelectionTests.swift
//  SocialMediaManagerTests
//
//  Created by D on 2026-12-06.
//
//  No ModelContainer here on purpose: SocialMediaPost has relationships (MediaItem,
//  PublicationResult), so a partial schema crashes at container creation. Attribute
//  read/write on a plain instance is sufficient to test the blob round-trip.
//

import Foundation
import Testing
@testable import SocialMediaManager

struct PlatformPublishSelectionTests {
    @Test func selection_roundTripsThroughPostStorage() {
        let post = SocialMediaPost(title: "t", content: "c", selectedPlatforms: [.instagram])

        post.setSelection(PlatformPublishSelection(format: .story, visibility: nil), for: .instagram)

        #expect(post.selection(for: .instagram) == PlatformPublishSelection(format: .story, visibility: nil))
        #expect(post.selection(for: .telegram) == nil)

        let data = post.publishOptionsData
        #expect(data != nil)
        let decoded = PlatformPublishSelection.decodeStore(data!)
        #expect(decoded[.instagram] == PlatformPublishSelection(format: .story, visibility: nil))
    }

    @Test func selection_isNilForUnsetPlatform() {
        let post = SocialMediaPost(title: "t", content: "c", selectedPlatforms: [])
        #expect(post.selection(for: .facebook) == nil)
    }

    @Test func decodeStore_returnsEmptyForGarbageData() {
        #expect(PlatformPublishSelection.decodeStore(Data("nope".utf8)).isEmpty)
    }
}
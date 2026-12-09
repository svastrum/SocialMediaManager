//
//  MediaFactsTests.swift
//  SocialMediaManagerTests
//
//  Created by D on 2026-12-06.
//
//  Fixtures are pre-generated golden videos (SocialMediaManagerTests/TestFixtures).
//  Generating them in-test with AVAssetWriter is not viable: the simulator's encoder
//  throws when pixel buffers are appended without ready-state waits, and the whole
//  adaptor path is deprecated on current SDKs. Fixtures were generated on the host
//  with the same AVAssetWriter pipeline plus isReadyForMoreMediaData backpressure waits.
//

import AVFoundation
import Testing
import Foundation
@testable import SocialMediaManager

struct MediaFactsTests {
    @Test func extract_reportsDurationAndVerticalAspect() async throws {
        let facts = await AVFoundationVideoMetadataExtractor()
            .extract(from: fixtureURL("fixture-vertical.mp4"))
        #expect(facts != nil)
        #expect(facts!.durationSeconds > 0.5)
        #expect(facts!.durationSeconds < 2.0)
        #expect(facts!.width == 64)
        #expect(facts!.height == 128)
        #expect(facts!.isVerticalOrSquare == true)
    }

    @Test func extract_reportsLandscapeAspect() async throws {
        let facts = await AVFoundationVideoMetadataExtractor()
            .extract(from: fixtureURL("fixture-landscape.mp4"))
        #expect(facts?.isVerticalOrSquare == false)
        #expect(facts?.width == 128)
        #expect(facts?.height == 64)
    }

    @Test func extract_returnsNilForNonVideoData() async throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: false)
            .appendingPathExtension("mov")
        try Data("not video".utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        let facts = await AVFoundationVideoMetadataExtractor().extract(from: url)
        #expect(facts == nil)
    }

    /// Fixtures are read from the source tree next to this file; bundle lookup for
    /// synchronized-group test resources is unreliable across Xcode versions.
    private func fixtureURL(_ name: String) -> URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .appendingPathComponent("TestFixtures")
            .appendingPathComponent(name)
    }
}
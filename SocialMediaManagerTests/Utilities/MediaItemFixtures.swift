//
//  MediaItemFixtures.swift
//  SocialMediaManagerTests
//
//  Created by D on 2026-12-06.
//

import Foundation
@testable import SocialMediaManager

/// Shared fixture store + builder for file-backed MediaItems in tests.
enum MediaItemFixtures {
    static let store = MediaStore(
        rootDirectory: FileManager.default.temporaryDirectory
            .appendingPathComponent("MediaFixtures-\(ProcessInfo.processInfo.processIdentifier)", isDirectory: true))

    /// Saves `data` through the fixture store and returns a file-backed MediaItem.
    static func make(data: Data, type: MediaItem.MediaType) throws -> MediaItem {
        let ext = type == .image ? "jpg" : "mov"
        let filename = try store.save(data: data, fileExtension: ext)
        return MediaItem(filename: filename, type: type)
    }
}
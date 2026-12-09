//
//  MediaStoreTests.swift
//  SocialMediaManagerTests
//
//  Created by D on 2026-12-06.
//

import Foundation
import Testing
@testable import SocialMediaManager

struct MediaStoreTests {
    private func tempStore() -> (MediaStore, URL) {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("MediaStoreTests-\(UUID().uuidString)", isDirectory: true)
        return (MediaStore(rootDirectory: root), root)
    }

    @Test func save_createsFileAndReturnsFilename() throws {
        let (store, root) = tempStore()
        let filename = try store.save(data: Data("hello".utf8), fileExtension: "jpg")
        #expect(!filename.isEmpty)
        #expect(FileManager.default.fileExists(atPath: root.appendingPathComponent(filename).path))
        #expect(try Data(contentsOf: store.url(for: filename)!) == Data("hello".utf8))
    }

    @Test func url_returnsNilForMissingAndNilFilenames() throws {
        let (store, _) = tempStore()
        #expect(store.url(for: nil) == nil)
        #expect(store.url(for: "") == nil)
        #expect(store.url(for: "does-not-exist.jpg") == nil)
    }

    @Test func delete_removesFileAndIsIdempotent() throws {
        let (store, root) = tempStore()
        let filename = try store.save(data: Data("x".utf8), fileExtension: "mov")
        store.delete(filename: filename)
        #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent(filename).path))
        store.delete(filename: filename) // idempotent
        store.delete(filename: nil)      // no-op
    }

    @Test func size_reportsFileBytes() throws {
        let (store, _) = tempStore()
        let filename = try store.save(data: Data(repeating: 0xAB, count: 1234), fileExtension: "jpg")
        #expect(store.size(of: filename) == 1234)
        #expect(store.size(of: nil) == nil)
        #expect(store.size(of: "missing.jpg") == nil)
    }

    @Test func sweepOrphans_deletesUnreferencedFilesOnly() throws {
        let (store, root) = tempStore()
        let keep = try store.save(data: Data("a".utf8), fileExtension: "jpg")
        let drop1 = try store.save(data: Data("b".utf8), fileExtension: "jpg")
        let drop2 = try store.save(data: Data("c".utf8), fileExtension: "mov")

        store.sweepOrphans(referencedFilenames: [keep])

        #expect(store.url(for: keep) != nil)
        #expect(store.url(for: drop1) == nil)
        #expect(store.url(for: drop2) == nil)
        let remaining = try FileManager.default.contentsOfDirectory(atPath: root.path)
        #expect(remaining == [keep])
    }
}
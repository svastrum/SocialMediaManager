//
//  MediaStore.swift
//  SocialMediaManager
//
//  Created by D on 2026-12-06.
//
//  Filesystem home for post media. SwiftData stores only filenames; this is
//  the single component that touches the media directory.
//

import Foundation

enum MediaStoreError: Error, LocalizedError {
    case cannotWrite(underlying: Error)

    var errorDescription: String? {
        switch self {
        case .cannotWrite(let error): return "Could not write media file: \(error.localizedDescription)"
        }
    }
}

final class MediaStore: Sendable {
    static let shared = MediaStore()

    let rootDirectory: URL

    init(rootDirectory: URL = MediaStore.defaultRootDirectory()) {
        self.rootDirectory = rootDirectory
    }

    static func defaultRootDirectory() -> URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let directory = appSupport.appendingPathComponent("media", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    /// Writes `data` as `<UUID>.<fileExtension>`; returns the filename.
    func save(data: Data, fileExtension: String) throws -> String {
        try? FileManager.default.createDirectory(at: rootDirectory, withIntermediateDirectories: true)
        let filename = "\(UUID().uuidString).\(fileExtension)"
        let url = rootDirectory.appendingPathComponent(filename)
        do {
            try data.write(to: url, options: .atomic)
            return filename
        } catch {
            throw MediaStoreError.cannotWrite(underlying: error)
        }
    }

    /// Resolves a stored filename; nil for nil/empty/missing files.
    func url(for filename: String?) -> URL? {
        guard let filename, !filename.isEmpty else { return nil }
        let url = rootDirectory.appendingPathComponent(filename)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    func delete(filename: String?) {
        guard let filename, !filename.isEmpty else { return }
        try? FileManager.default.removeItem(at: rootDirectory.appendingPathComponent(filename))
    }

    func size(of filename: String?) -> Int? {
        guard let url = url(for: filename),
              let attributes = try? FileManager.default.attributesOfItem(atPath: url.path),
              let bytes = attributes[.size] as? Int else { return nil }
        return bytes
    }

    /// Deletes files in the root that no MediaItem references. Best-effort.
    func sweepOrphans(referencedFilenames: Set<String>) {
        guard let contents = try? FileManager.default.contentsOfDirectory(
            at: rootDirectory, includingPropertiesForKeys: nil) else { return }
        for url in contents where !referencedFilenames.contains(url.lastPathComponent) {
            try? FileManager.default.removeItem(at: url)
        }
    }
}
//
//  MediaOrphanSweeper.swift
//  SocialMediaManager
//
//  Created by D on 2026-12-06.
//

import Foundation
import SwiftData
import os

private let _sweeperLogger = Logger(subsystem: "com.socialmediamanager", category: "MediaOrphanSweeper")

/// Deletes media files no MediaItem references. Runs at most once per process
/// launch so in-flight compose previews (whose files exist before any MediaItem
/// is inserted) are never swept mid-session.
enum MediaOrphanSweeper {
    private nonisolated(unsafe) static var hasSwept = false

    @MainActor
    static func sweepIfNeeded(modelContext: ModelContext, store: MediaStore = .shared) {
        guard !hasSwept else { return }
        let referenced: Set<String>
        do {
            referenced = Set(
                (try modelContext.fetch(FetchDescriptor<MediaItem>()))
                    .compactMap(\.filename))
        } catch {
            // Fail safe: without a trustworthy reference set, sweeping would
            // delete every media file. Skip the sweep; hasSwept stays unset so
            // a later view appearance can retry (retries are bounded by user
            // navigation, never a tight loop).
            _sweeperLogger.error(
                "Orphan sweep skipped: media reference fetch failed: \(error.localizedDescription, privacy: .public)")
            return
        }
        hasSwept = true
        store.sweepOrphans(referencedFilenames: referenced)
    }
}

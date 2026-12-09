//
//  PostDeletion.swift
//  SocialMediaManager
//
//  Created by D on 2026-12-07.
//

import Foundation
import SwiftData

/// Deletes a post together with its media files.
///
/// Spec §4: SwiftData's `.cascade` delete rule removes related rows but does not
/// run code, so the post-delete UI handler must delete each MediaItem's file
/// *before* `context.delete(post)`. Extracted from the view so a unit test can
/// drive the whole handler against an in-memory container and a fixture store.
enum PostDeletion {
    @MainActor
    static func delete(_ post: SocialMediaPost,
                       context: ModelContext,
                       store: MediaStore = .shared) throws {
        // Delete each media file BEFORE context.delete: SwiftData's .cascade rule
        // removes the child rows but never runs code, so the files would orphan.
        for item in post.mediaItems {
            store.delete(filename: item.filename)
        }
        context.delete(post)
        try context.save()
    }
}
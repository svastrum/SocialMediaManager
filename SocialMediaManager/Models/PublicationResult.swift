//
//  PublicationResult.swift
//  SocialMediaManager
//
//  Created by D on 2026-05-12.
//

import Foundation
import SwiftData

// MARK: - PublishStatus

public enum PublishStatus: String, Codable, Sendable {
    case pending
    case published
    case failed
}

// MARK: - PublicationResult

@Model
public final class PublicationResult {
    var platform: String = ""
    var status: PublishStatus = PublishStatus.pending
    var postURL: String = ""
    var error: String = ""
    var publishedAt: Date? = nil
    var attempts: Int = 0

    // .nullify (not .cascade): the parent's to-many `.cascade` already owns
    // parent→child deletion. A `.cascade` here meant "deleting a result also
    // deletes its post", which made post deletion re-enter itself recursively
    // (cascade cycle → stack-overflow EXC_BAD_ACCESS in SwiftData's graph
    // traversal). Fixed in Task 2b.
    @Relationship(deleteRule: .nullify, inverse: \SocialMediaPost.publicationResults)
    var post: SocialMediaPost?

    init(platform: SocialPlatform, post: SocialMediaPost, status: PublishStatus = .pending, postURL: String = "", error: String = "", publishedAt: Date? = nil, attempts: Int = 0) {
        self.platform = platform.rawValue
        self.post = post
        self.status = status
        self.postURL = postURL
        self.error = error
        self.publishedAt = publishedAt
        self.attempts = attempts
    }
}

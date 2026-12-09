//
//  MediaHost.swift
//  SocialMediaManager
//
//  Created by D on 2026-12-06.
//

import Foundation

/// Hosts media publicly so platforms that fetch media by URL (Instagram) can consume it.
protocol MediaHost: Sendable {
    func upload(fileURL: URL, filename: String, contentType: String) async throws -> URL
    func delete(publicURL: URL) async
}

enum S3HostError: Error, LocalizedError {
    case invalidConfig
    case uploadFailed(status: Int)

    var errorDescription: String? {
        switch self {
        case .invalidConfig: return "Media hosting is not configured correctly."
        case .uploadFailed(let status): return "Media upload failed (status \(status))."
        }
    }
}
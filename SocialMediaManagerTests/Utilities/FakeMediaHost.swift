//
//  FakeMediaHost.swift
//  SocialMediaManagerTests
//
//  Created by D on 2026-12-06.
//

import Foundation
@testable import SocialMediaManager

final class FakeMediaHost: MediaHost, @unchecked Sendable {
    private(set) var uploads: [(fileURL: URL, filename: String, contentType: String)] = []
    private(set) var deletes: [URL] = []
    var uploadFails = false

    func upload(fileURL: URL, filename: String, contentType: String) async throws -> URL {
        if uploadFails { throw S3HostError.uploadFailed(status: -1) }
        uploads.append((fileURL, filename, contentType))
        return URL(string: "https://fake.host/\(uploads.count)/\(filename)")!
    }

    func delete(publicURL: URL) async { deletes.append(publicURL) }
}
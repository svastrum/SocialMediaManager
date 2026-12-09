//
//  MultipartBodyBuilderTests.swift
//  SocialMediaManagerTests
//
//  Created by D on 2026-12-06.
//

import Foundation
import Testing
@testable import SocialMediaManager

struct MultipartBodyBuilderTests {
    @Test func build_assemblesTextPartFilePartAndClosingBoundary() throws {
        let source = FileManager.default.temporaryDirectory
            .appendingPathComponent("fb-source-\(UUID().uuidString).jpg")
        let bytes = Data(repeating: 0x42, count: 5000)
        try bytes.write(to: source)
        defer { try? FileManager.default.removeItem(at: source) }

        let (multipartURL, contentType) = try MultipartBodyBuilder.build(
            textParts: [("caption", "hello world")],
            filePartName: "source",
            filePartFilename: "photo.jpg",
            fileContentType: "image/jpeg",
            sourceURL: source,
            boundary: "Boundary-TEST")
        defer { try? FileManager.default.removeItem(at: multipartURL) }

        #expect(contentType == "multipart/form-data; boundary=Boundary-TEST")

        // Exact expected composition: caption part, file part header, raw bytes, closing boundary.
        let expected = Data([
            "--Boundary-TEST\r\n",
            "Content-Disposition: form-data; name=\"caption\"\r\n\r\n",
            "hello world\r\n",
            "--Boundary-TEST\r\n",
            "Content-Disposition: form-data; name=\"source\"; filename=\"photo.jpg\"\r\n",
            "Content-Type: image/jpeg\r\n\r\n",
        ].joined().utf8) + bytes
            + Data("\r\n--Boundary-TEST--\r\n".utf8)

        #expect(try Data(contentsOf: multipartURL) == expected)
    }

    @Test @MainActor func publish_failsHonestlyWhenAttachedMediaFileIsMissing() async throws {
        // An empty store: every filename lookup misses, so a post with attached
        // media must fail instead of silently degrading to a text-only publish.
        let store = MediaStore(
            rootDirectory: FileManager.default.temporaryDirectory
                .appendingPathComponent("fb-missing-\(UUID().uuidString)", isDirectory: true))
        let publisher = FacebookPublisher(mediaStore: store)

        var credentials = PlatformCredential(apiKey: "")
        credentials.accessToken = "test-token"

        let videoPost = SocialMediaPost(
            title: "t", content: "c",
            mediaItems: [MediaItem(filename: nil, type: .video)])
        let videoResult = try await publisher.publish(post: videoPost, credentials: credentials)
        #expect(videoResult.status == .failed)
        #expect(videoResult.error == "Media file missing — re-attach the media.")

        let imagePost = SocialMediaPost(
            title: "t", content: "c",
            mediaItems: [MediaItem(filename: nil, type: .image)])
        let imageResult = try await publisher.publish(post: imagePost, credentials: credentials)
        #expect(imageResult.status == .failed)
    }
}

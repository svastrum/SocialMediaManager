//
//  S3SigV4Tests.swift
//  SocialMediaManagerTests
//
//  Created by D on 2026-12-06.
//

import Foundation
import Testing
@testable import SocialMediaManager

struct S3SigV4Tests {
    /// AWS SigV4 "get-vanilla" style vector, computed with the documented algorithm:
    /// GET / , host example.amazonaws.com, empty payload, 20150830T123600Z.
    @Test func authorization_matchesKnownVector() throws {
        var components = DateComponents()
        components.year = 2015; components.month = 8; components.day = 30
        components.hour = 12; components.minute = 36; components.second = 0
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let date = try #require(calendar.date(from: components))

        let headers = S3SigV4.authorization(
            method: "GET",
            url: URL(string: "https://example.amazonaws.com/")!,
            payloadHash: "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855",
            parameters: .init(
                accessKeyID: "AKIDEXAMPLE",
                secretAccessKey: "wJalrXUtnFEMI/K7MDENG+bPxRfiCYEXAMPLEKEY",
                region: "us-east-1",
                service: "service"),
            date: date)

        #expect(headers["x-amz-date"] == "20150830T123600Z")
        #expect(headers["Authorization"] ==
            "AWS4-HMAC-SHA256 Credential=AKIDEXAMPLE/20150830/us-east-1/service/aws4_request, "
            + "SignedHeaders=host, "
            + "Signature=fa74fb782574d48baea5d44afde6391c3308ac0522e5e438ded9273c0adabadf")
    }

    @Test func sha256Hex_matchesEmptyStringVector() {
        #expect(S3SigV4.sha256Hex(Data()) ==
            "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855")
    }

    @Test func sha256Hex_fileURL_matchesInMemoryHash() throws {
        let payload = Data((0..<300_000).map { UInt8($0 % 251) })
        let fileURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("sigv4-filehash-\(UUID().uuidString).bin")
        try payload.write(to: fileURL)
        defer { try? FileManager.default.removeItem(at: fileURL) }

        #expect(try S3SigV4.sha256Hex(fileURL: fileURL) == S3SigV4.sha256Hex(payload))
    }

    @Test func sha256Hex_fileURL_handlesChunkBoundaries() throws {
        // 3-byte chunks over 10 bytes: exercises multi-chunk Update path.
        let payload = Data("0123456789".utf8)
        let fileURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("sigv4-chunks-\(UUID().uuidString).bin")
        try payload.write(to: fileURL)
        defer { try? FileManager.default.removeItem(at: fileURL) }

        #expect(try S3SigV4.sha256Hex(fileURL: fileURL, chunkSize: 3) == S3SigV4.sha256Hex(payload))
    }
}
//
//  MultipartBodyBuilder.swift
//  SocialMediaManager
//
//  Created by D on 2026-12-06.
//
//  Generalized from FacebookMultipart (Task 7b): shared multipart/form-data
//  assembly for publishers that upload media from file.
//

import Foundation

/// Assembles a multipart/form-data body into a temp file so large media never sits in RAM:
/// text parts first, then one file part whose bytes are copied from `sourceURL` in chunks,
/// then the closing boundary. The caller owns and must delete the returned temp file.
enum MultipartBodyBuilder {
    static func build(
        textParts: [(name: String, value: String)],
        filePartName: String,
        filePartFilename: String,
        fileContentType: String,
        sourceURL: URL,
        boundary: String = "Boundary-\(UUID().uuidString)"
    ) throws -> (url: URL, contentType: String) {
        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        try Data().write(to: tempURL)
        // Clean up the partial temp file if assembly throws; the caller's defer
        // is not installed until build returns.
        do {
            let handle = try FileHandle(forWritingTo: tempURL)
            defer { try? handle.close() }

            func write(_ string: String) throws {
                try handle.write(contentsOf: Data(string.utf8))
            }

            for part in textParts {
                try write("--\(boundary)\r\n")
                try write("Content-Disposition: form-data; name=\"\(part.name)\"\r\n\r\n")
                try write("\(part.value)\r\n")
            }
            try write("--\(boundary)\r\n")
            try write("Content-Disposition: form-data; name=\"\(filePartName)\"; filename=\"\(filePartFilename)\"\r\n")
            try write("Content-Type: \(fileContentType)\r\n\r\n")

            let source = try FileHandle(forReadingFrom: sourceURL)
            defer { try? source.close() }
            while true {
                let chunk = try source.read(upToCount: 1_048_576) ?? Data()
                if chunk.isEmpty { break }
                try handle.write(contentsOf: chunk)
            }
            try write("\r\n--\(boundary)--\r\n")
            return (tempURL, "multipart/form-data; boundary=\(boundary)")
        } catch {
            try? FileManager.default.removeItem(at: tempURL)
            throw error
        }
    }
}
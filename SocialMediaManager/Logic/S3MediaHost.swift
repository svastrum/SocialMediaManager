//
//  S3MediaHost.swift
//  SocialMediaManager
//
//  Created by D on 2026-12-06.
//

import Foundation

struct S3MediaHost: MediaHost {
    var config: InstagramHostingConfig
    var session: URLSession = .shared

    func upload(fileURL: URL, filename: String, contentType: String) async throws -> URL {
        let key = "\(UUID().uuidString)-\(filename)"
        guard let objectURL = config.objectURL(for: key) else { throw S3HostError.invalidConfig }
        let payloadHash = try S3SigV4.sha256Hex(fileURL: fileURL)
        var request = URLRequest(url: objectURL)
        request.httpMethod = "PUT"
        request.setValue(contentType, forHTTPHeaderField: "Content-Type")
        let parameters = S3SigV4.Parameters(
            accessKeyID: config.accessKeyID,
            secretAccessKey: config.secretAccessKey,
            region: config.region)
        for (field, value) in S3SigV4.authorization(
            method: "PUT", url: objectURL,
            payloadHash: payloadHash,
            parameters: parameters, date: Date()) {
            request.setValue(value, forHTTPHeaderField: field)
        }
        let (_, response) = try await session.upload(for: request, fromFile: fileURL)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            throw S3HostError.uploadFailed(status: (response as? HTTPURLResponse)?.statusCode ?? -1)
        }
        guard let publicURL = config.publicURL(for: key) else { throw S3HostError.invalidConfig }
        return publicURL
    }

    func delete(publicURL: URL) async {
        guard let key = config.key(forPublicURL: publicURL),
              let objectURL = config.objectURL(for: key) else { return }
        var request = URLRequest(url: objectURL)
        request.httpMethod = "DELETE"
        let parameters = S3SigV4.Parameters(
            accessKeyID: config.accessKeyID,
            secretAccessKey: config.secretAccessKey,
            region: config.region)
        for (field, value) in S3SigV4.authorization(
            method: "DELETE", url: objectURL,
            payloadHash: S3SigV4.sha256Hex(Data()),
            parameters: parameters, date: Date()) {
            request.setValue(value, forHTTPHeaderField: field)
        }
        _ = try? await session.data(for: request)
    }
}
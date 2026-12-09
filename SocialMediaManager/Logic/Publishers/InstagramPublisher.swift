//
//  InstagramPublisher.swift
//  SocialMediaManager
//
//  Created by D on 2025-11-21.
//
//  Publishes via the Instagram API with Instagram Login: media is hosted through a
//  MediaHost (public URL requirement), then a container is created, published, and polled
//  until finished. Replaces the discontinued Basic Display request format.
//

import Foundation
import os

@MainActor
class InstagramPublisher: PublishingService {

    enum InstagramError: Error, LocalizedError {
        case missingCredentials
        case missingHostingConfig
        case incompleteHostingConfig
        case insecureHostingURL
        case noMedia
        case multipleMediaItems
        case mediaFileMissing
        case tokenExpired
        case processingFailed
        case apiError(code: Int, message: String)

        var errorDescription: String? {
            switch self {
            case .missingCredentials:
                return "Invalid Instagram access token."
            case .missingHostingConfig:
                return "Instagram media hosting is not configured."
            case .incompleteHostingConfig:
                return "Instagram media hosting is partially configured."
            case .insecureHostingURL:
                return "Instagram media hosting URLs must use https."
            case .noMedia:
                return "Instagram requires media content."
            case .multipleMediaItems:
                return "Publish one media item per Instagram post (carousels are not supported yet)."
            case .mediaFileMissing:
                return "Media file missing — re-attach the media."
            case .tokenExpired:
                return "Instagram token expired — re-paste a fresh one in Settings."
            case .processingFailed:
                return "Instagram did not finish processing the media."
            case .apiError(let code, let message):
                return "Instagram API error (\(code)): \(message)"
            }
        }
    }

    /// Pinned Graph API version. Verified 2026-12-06 against Meta's Graph API changelog
    /// (latest release v27.0, 2026-11-04); bump when Meta deprecates v27.
    static let apiVersion = "v27.0"

    var supportedOptions: [PlatformOptionKind] { [.format] }

    private let logger = Logger(subsystem: "com.socialmediamanager.instagram", category: "Publisher")
    private let hostProvider: (InstagramHostingConfig) -> MediaHost
    private let session: URLSession
    private let mediaStore: MediaStore

    init(
        hostProvider: @escaping (InstagramHostingConfig) -> MediaHost = { S3MediaHost(config: $0) },
        session: URLSession = .shared,
        mediaStore: MediaStore = .shared
    ) {
        self.hostProvider = hostProvider
        self.session = session
        self.mediaStore = mediaStore
    }

    func publish(post: SocialMediaPost, credentials: PlatformCredential) async throws -> PublicationResult {
        func failed(_ error: InstagramError) -> PublicationResult {
            PublicationResult(platform: .instagram, post: post, status: .failed,
                              error: error.errorDescription ?? "")
        }
        guard !credentials.accessToken.isEmpty else { return failed(.missingCredentials) }
        switch InstagramHostingConfig.validate(credentials) {
        case .incompleteFields: return failed(.incompleteHostingConfig)
        case .templateMissingKeyPlaceholder: return failed(.missingHostingConfig)
        case .insecureURL: return failed(.insecureHostingURL)
        case .none: break
        }
        guard let config = InstagramHostingConfig.resolve(credentials) else {
            return failed(.missingHostingConfig)
        }
        guard let item = post.mediaItems.first else { return failed(.noMedia) }
        guard post.mediaItems.count == 1 else { return failed(.multipleMediaItems) }
        guard let fileURL = mediaStore.url(for: item.filename) else {
            return failed(.mediaFileMissing)
        }

        let host = hostProvider(config)
        let publicURL: URL
        do {
            publicURL = try await host.upload(
                fileURL: fileURL, filename: "instagram-post",
                contentType: item.type == .video ? "video/mp4" : "image/jpeg")
        } catch {
            return PublicationResult(platform: .instagram, post: post, status: .failed,
                                     error: error.localizedDescription)
        }

        let outcome = await publishCore(
            credentials: credentials, post: post, item: item, publicURL: publicURL,
            format: post.selection(for: .instagram)?.format, caption: post.content, failed: failed)
        // Deterministic best-effort cleanup: awaited, so tests can assert on it and a failed
        // publish does not leave the object publicly hosted either.
        await host.delete(publicURL: publicURL)
        return outcome
    }

    private func publishCore(
        credentials: PlatformCredential,
        post: SocialMediaPost,
        item: MediaItem,
        publicURL: URL,
        format: PublishFormat?,
        caption: String,
        failed: (InstagramError) -> PublicationResult
    ) async -> PublicationResult {
        do {
            let containerID = try await createContainer(
                credentials: credentials, isVideo: item.type == .video,
                publicURL: publicURL, format: format, caption: caption)
            let mediaID = try await publishContainer(credentials: credentials, containerID: containerID)
            try await pollUntilFinished(credentials: credentials, containerID: containerID)
            let permalink = try await fetchPermalink(credentials: credentials, mediaID: mediaID)
            logger.info("Instagram media published: \(permalink)")
            return PublicationResult(platform: .instagram, post: post, status: .published,
                                     postURL: permalink)
        } catch let error as InstagramError {
            return failed(error)
        } catch {
            return PublicationResult(platform: .instagram, post: post, status: .failed,
                                     error: error.localizedDescription)
        }
    }

    // MARK: - Graph calls

    private func graphRequest(
        path: String, method: String, query: [String: String] = [:]
    ) throws -> URLRequest {
        guard var components = URLComponents(
            string: "https://graph.instagram.com/\(Self.apiVersion)\(path)") else {
            throw InstagramError.apiError(code: -1, message: "invalid graph URL")
        }
        let items = query.map { URLQueryItem(name: $0.key, value: $0.value) }
        if !items.isEmpty { components.queryItems = items }
        guard let url = components.url else {
            throw InstagramError.apiError(code: -1, message: "invalid graph URL")
        }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        return request
    }

    private func createContainer(
        credentials: PlatformCredential,
        isVideo: Bool,
        publicURL: URL,
        format: PublishFormat?,
        caption: String
    ) async throws -> String {
        var body: [String: Any] = [
            "caption": caption,
            "media_type": mediaType(for: format, isVideo: isVideo),
        ]
        body[isVideo ? "video_url" : "image_url"] = publicURL.absoluteString
        var request = try graphRequest(
            path: "/me/media", method: "POST", query: ["access_token": credentials.accessToken])
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        let json = try await graphJSON(request)
        return try jsonID(json)
    }

    private func publishContainer(credentials: PlatformCredential, containerID: String) async throws -> String {
        var request = try graphRequest(
            path: "/me/media_publish", method: "POST",
            query: ["access_token": credentials.accessToken])
        request.httpBody = try JSONSerialization.data(withJSONObject: ["creation_id": containerID])
        let json = try await graphJSON(request)
        return try jsonID(json)
    }

    private func pollUntilFinished(credentials: PlatformCredential, containerID: String) async throws {
        let policy = RetryPolicy.asyncPolling
        for attempt in 1...policy.maxAttempts {
            let request = try graphRequest(
                path: "/\(containerID)", method: "GET",
                query: ["fields": "status", "access_token": credentials.accessToken])
            let json = try await graphJSON(request)
            let status = json["status"] as? String ?? ""
            if status == "FINISHED" { return }
            if status == "ERROR" { throw InstagramError.processingFailed }
            try await Task.sleep(for: .seconds(policy.delay(forAttempt: attempt)))
        }
        throw InstagramError.processingFailed
    }

    private func fetchPermalink(credentials: PlatformCredential, mediaID: String) async throws -> String {
        let request = try graphRequest(
            path: "/\(mediaID)", method: "GET",
            query: ["fields": "permalink", "access_token": credentials.accessToken])
        let json = try await graphJSON(request)
        return json["permalink"] as? String ?? ""
    }

    private func graphJSON(_ request: URLRequest) async throws -> [String: Any] {
        let (data, response) = try await session.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? -1
        let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        if let error = json["error"] as? [String: Any], !(200...299).contains(status) {
            let code = error["code"] as? Int ?? -1
            if code == 190 { throw InstagramError.tokenExpired }
            throw InstagramError.apiError(code: code, message: error["message"] as? String ?? "")
        }
        guard (200...299).contains(status) else {
            throw InstagramError.apiError(
                code: status, message: String(data: data, encoding: .utf8) ?? "")
        }
        return json
    }

    private func jsonID(_ json: [String: Any]) throws -> String {
        if let id = json["id"] as? String { return id }
        if let error = json["error"] as? [String: Any] {
            let code = error["code"] as? Int ?? -1
            if code == 190 { throw InstagramError.tokenExpired }
            throw InstagramError.apiError(code: code, message: error["message"] as? String ?? "")
        }
        throw InstagramError.apiError(code: -1, message: "no id in response")
    }

    private func mediaType(for format: PublishFormat?, isVideo: Bool) -> String {
        switch format {
        case .reel: return "REELS"
        case .story: return "STORIES"
        case .feedVideo: return isVideo ? "VIDEO" : "IMAGE"
        case .video: return "VIDEO"
        case .none: return isVideo ? "REELS" : "IMAGE"
        }
    }
}
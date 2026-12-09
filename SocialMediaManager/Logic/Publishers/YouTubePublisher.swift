//
//  YouTubePublisher.swift
//  SocialMediaManager
//
//  Created by D on 2025-11-21.
//
//  OAuth 2.0 publishing via the YouTube Data API v3 resumable upload path.
//  Tokens come from GoogleOAuthCoordinator (stored in PlatformCredential);
//  the API-key flow this file used to attempt cannot upload and is gone.
//

import Foundation
import os
import Security

@MainActor
class YouTubePublisher: PublishingService {

    enum YouTubeError: Error, LocalizedError {
        case notConfigured
        case invalidURL
        case networkError(Error)
        case apiError(statusCode: Int, message: String)
        case missingUploadSession
        case missingVideoId
        case authorizationExpired
        case imageNotSupported
        case textNotSupported
        case mediaFileMissing

        var errorDescription: String? {
            switch self {
            case .notConfigured:
                return "YouTube is not connected. Add your OAuth Client ID in Settings and tap Connect Google Account."
            case .invalidURL:
                return "Failed to construct a valid YouTube API URL."
            case .networkError(let error):
                return "Network error: \(error.localizedDescription)"
            case .apiError(let statusCode, let message):
                return "YouTube API error (\(statusCode)): \(message)"
            case .missingUploadSession:
                return "YouTube did not return an upload session URL."
            case .missingVideoId:
                return "Upload succeeded but no video ID was returned."
            case .authorizationExpired:
                return "Google authorization expired — reconnect YouTube in Settings."
            case .imageNotSupported:
                return "YouTube does not support image-only posts. Upload as a video instead."
            case .textNotSupported:
                return "YouTube does not support text-only posts. Upload a video instead."
            case .mediaFileMissing:
                return "Media file missing — re-attach the video."
            }
        }
    }

    private static let logger = Logger(subsystem: "com.socialmediamanager.youtube", category: "Publisher")
    private let session: URLSession
    private let mediaStore: MediaStore
    private let onTokenRefresh: (PlatformCredential) -> Void

    /// The whole-file resumable PUT gives Google no interim response, so it can
    /// exceed `URLSession.shared`'s default 60 s `timeoutIntervalForRequest`
    /// idle window on large clips. Production uses a dedicated session with a
    /// much longer request timeout; tests inject `stubSession()`.
    nonisolated static let uploadSession: URLSession = {
        let configuration = URLSessionConfiguration.default
        configuration.timeoutIntervalForRequest = 900
        return URLSession(configuration: configuration)
    }()

    init(
        session: URLSession = YouTubePublisher.uploadSession,
        onTokenRefresh: ((PlatformCredential) -> Void)? = nil,
        mediaStore: MediaStore = .shared
    ) {
        self.session = session
        self.mediaStore = mediaStore
        self.onTokenRefresh = onTokenRefresh ?? { credential in
            // Default write-back: persist the refreshed credential so a Google
            // refresh-token rotation can't leave a stale token stored. Failures
            // are logged, not thrown — the upload can still proceed with the
            // refreshed in-memory credential even if persistence fails.
            guard let data = credential.encodeToKeychainData() else { return }
            let status = KeychainHelper.save(key: SocialPlatform.youTube.keychainKey, data: data)
            guard status != errSecSuccess else { return }
            YouTubePublisher.logger.error(
                "Failed to persist refreshed YouTube credential (OSStatus \(status, privacy: .public))")
        }
    }

    var supportedOptions: [PlatformOptionKind] { [.visibility] }

    // MARK: Pure helpers

    /// YouTube privacy levels. `.friends` is not offered for YouTube (the capability
    /// profile lists public/unlisted/private only); map it to the safe value.
    static func privacyStatus(for visibility: Visibility) -> String {
        switch visibility {
        case .publicVisibility: return "public"
        case .unlisted: return "unlisted"
        case .privateVisibility, .friends: return "private"
        }
    }

    /// YouTube requires a non-empty title of at most 100 characters.
    static func videoTitle(title: String, content: String) -> String {
        let candidate: String
        if !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            candidate = title
        } else {
            candidate = String(content.split(whereSeparator: \.isNewline).first ?? "")
        }
        let trimmed = candidate.trimmingCharacters(in: .whitespacesAndNewlines)
        let final = trimmed.isEmpty ? "Untitled video" : trimmed
        return String(final.prefix(100))
    }

    static func uploadMetadata(title: String, description: String, privacyStatus: String) -> [String: Any] {
        // YouTube rejects descriptions over 5000 characters with a 400.
        let cappedDescription = String(description.prefix(5000))
        return [
            "snippet": ["title": title, "description": cappedDescription],
            "status": ["privacyStatus": privacyStatus],
        ]
    }

    static func clientID(from credentials: PlatformCredential) -> String? {
        let id = (credentials.extra?["oauthClientId"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return id.isEmpty ? nil : id
    }

    static func hasTokens(_ credentials: PlatformCredential) -> Bool {
        !credentials.accessToken.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || !credentials.refreshToken.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// Refresh when we hold a refresh token and the access token is missing,
    /// expired, or expiring within 5 minutes.
    static func needsRefresh(_ credentials: PlatformCredential, now: Date = .now) -> Bool {
        guard !credentials.refreshToken.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return false
        }
        guard let expiresAt = credentials.expiresAt else { return true }
        return expiresAt <= now.addingTimeInterval(300)
    }

    // MARK: Publish

    func publish(post: SocialMediaPost, credentials: PlatformCredential) async throws -> PublicationResult {
        guard let clientID = Self.clientID(from: credentials), Self.hasTokens(credentials) else {
            return failedResult(post: post, error: .notConfigured)
        }
        guard let videoItem = post.mediaItems.first(where: { $0.type == .video }) else {
            let error: YouTubeError = post.mediaItems.contains(where: { $0.type == .image })
                ? .imageNotSupported : .textNotSupported
            return failedResult(post: post, error: error)
        }
        guard let fileURL = mediaStore.url(for: videoItem.filename) else {
            return failedResult(post: post, error: .mediaFileMissing)
        }

        do {
            var credential = credentials
            if Self.needsRefresh(credentials) {
                credential = try await performRefresh(credentials, clientID: clientID)
            }
            let outcome = try await uploadWithOneRetry(
                post: post, fileURL: fileURL, credential: credential, clientID: clientID)
            credential = outcome.credential
            let videoID = outcome.videoID

            return try await pollForCompletion(
                platform: .youTube,
                itemId: videoID,
                post: post,
                credentials: credential,
                policy: .asyncPolling
            ) {
                try await self.checkVideoStatus(videoID: videoID, credential: credential)
            }
        } catch let error as YouTubeError {
            return failedResult(post: post, error: error)
        } catch {
            return failedResult(post: post, error: .networkError(error))
        }
    }

    // MARK: Upload internals

    private struct UploadOutcome {
        var videoID: String
        var credential: PlatformCredential
    }

    /// Upload once; on 401, refresh (if possible) and retry exactly once.
    private func uploadWithOneRetry(
        post: SocialMediaPost, fileURL: URL, credential: PlatformCredential, clientID: String
    ) async throws -> UploadOutcome {
        do {
            return try await uploadOnce(post: post, fileURL: fileURL, credential: credential)
        } catch YouTubeError.apiError(401, _) {
            guard !credential.refreshToken.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw YouTubeError.authorizationExpired
            }
            let refreshed = try await performRefresh(credential, clientID: clientID)
            return try await uploadOnce(post: post, fileURL: fileURL, credential: refreshed)
        }
    }

    private func uploadOnce(
        post: SocialMediaPost, fileURL: URL, credential: PlatformCredential
    ) async throws -> UploadOutcome {
        let title = Self.videoTitle(title: post.title, content: post.content)
        let fallbackVisibility = SocialPlatform.youTube.publishCapabilities.defaultVisibility ?? .publicVisibility
        let privacy = Self.privacyStatus(
            for: post.selection(for: .youTube)?.visibility ?? fallbackVisibility)
        let metadata = Self.uploadMetadata(title: title, description: post.content, privacyStatus: privacy)

        // Step 1: start the resumable session.
        guard let initURL = URL(
            string: "https://www.googleapis.com/upload/youtube/v3/videos?uploadType=resumable&part=snippet&part=status")
        else {
            throw YouTubeError.invalidURL
        }
        var initRequest = URLRequest(url: initURL)
        initRequest.httpMethod = "POST"
        initRequest.setValue("Bearer \(credential.accessToken)", forHTTPHeaderField: "Authorization")
        initRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let contentLength = (try? FileManager.default.attributesOfItem(atPath: fileURL.path)[.size] as? Int) ?? 0
        initRequest.setValue("\(contentLength)", forHTTPHeaderField: "X-Upload-Content-Length")
        initRequest.httpBody = try JSONSerialization.data(withJSONObject: metadata)

        let (initData, initResponse) = try await session.data(for: initRequest)
        guard let initHTTP = initResponse as? HTTPURLResponse else {
            throw YouTubeError.networkError(URLError(.unsupportedURL))
        }
        guard (200...299).contains(initHTTP.statusCode) else {
            throw YouTubeError.apiError(
                statusCode: initHTTP.statusCode,
                message: Self.errorMessage(from: initData) ?? "Upload init failed")
        }
        guard let location = initHTTP.value(forHTTPHeaderField: "Location"), !location.isEmpty,
              let uploadURL = URL(string: location) else {
            throw YouTubeError.missingUploadSession
        }

        // Step 2: PUT the video bytes, streamed from the MediaStore file.
        var putRequest = URLRequest(url: uploadURL)
        putRequest.httpMethod = "PUT"
        putRequest.setValue("video/mp4", forHTTPHeaderField: "Content-Type")

        let (putData, putResponse) = try await session.upload(for: putRequest, fromFile: fileURL)
        guard let putHTTP = putResponse as? HTTPURLResponse else {
            throw YouTubeError.networkError(URLError(.unsupportedURL))
        }
        guard (200...299).contains(putHTTP.statusCode) else {
            throw YouTubeError.apiError(
                statusCode: putHTTP.statusCode,
                message: Self.errorMessage(from: putData) ?? "Upload failed")
        }
        guard let json = try JSONSerialization.jsonObject(with: putData) as? [String: Any],
              let videoID = json["id"] as? String, !videoID.isEmpty else {
            throw YouTubeError.missingVideoId
        }

        Self.logger.info("Video uploaded with ID: \(videoID, privacy: .public)")
        return UploadOutcome(videoID: videoID, credential: credential)
    }

    private func performRefresh(
        _ credentials: PlatformCredential, clientID: String
    ) async throws -> PlatformCredential {
        do {
            let bundle = try await GoogleOAuthCoordinator.refresh(
                clientID: clientID,
                refreshToken: credentials.refreshToken,
                session: session)
            var updated = credentials
            updated.accessToken = bundle.accessToken
            updated.refreshToken = bundle.refreshToken
            updated.expiresAt = bundle.expiresAt
            // Persist the refreshed credential (covers the proactive refresh in
            // `publish` and the 401-retry path in `uploadWithOneRetry`); the
            // default write-back updates the Keychain.
            onTokenRefresh(updated)
            return updated
        } catch {
            throw YouTubeError.authorizationExpired
        }
    }

    private func checkVideoStatus(
        videoID: String, credential: PlatformCredential
    ) async throws -> (isComplete: Bool, postURL: String?) {
        guard var components = URLComponents(string: "https://www.googleapis.com/youtube/v3/videos") else {
            throw YouTubeError.invalidURL
        }
        components.queryItems = [
            URLQueryItem(name: "part", value: "status"),
            URLQueryItem(name: "id", value: videoID),
        ]
        guard let url = components.url else { throw YouTubeError.invalidURL }
        var request = URLRequest(url: url)
        request.setValue("Bearer \(credential.accessToken)", forHTTPHeaderField: "Authorization")

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            throw YouTubeError.apiError(
                statusCode: (response as? HTTPURLResponse)?.statusCode ?? -1,
                message: "Failed to check video status")
        }
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let items = json["items"] as? [[String: Any]],
              let item = items.first,
              let status = item["status"] as? [String: Any],
              let processing = status["processingStatus"] as? String else {
            return (false, nil)
        }
        if processing == "processed" {
            return (true, "https://www.youtube.com/watch?v=\(videoID)")
        }
        return (false, nil)
    }

    // MARK: Helpers

    private static func errorMessage(from data: Data) -> String? {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return String(data: data, encoding: .utf8)
        }
        if let error = json["error"] as? [String: Any], let message = error["message"] as? String {
            return message
        }
        if let message = json["error_message"] as? String {
            return message
        }
        return String(data: data, encoding: .utf8)
    }

    private func failedResult(post: SocialMediaPost, error: YouTubeError) -> PublicationResult {
        PublicationResult(
            platform: .youTube, post: post, status: .failed,
            error: error.localizedDescription, publishedAt: Date.now, attempts: 1)
    }
}

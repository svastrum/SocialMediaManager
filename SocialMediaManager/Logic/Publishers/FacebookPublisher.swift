//
//  FacebookPublisher.swift
//  SocialMediaManager
//
//  Created by D on 2025-11-21.
//

import Foundation
import os

@MainActor
class FacebookPublisher: PublishingService {

    enum FacebookError: Error, LocalizedError {
        case invalidAccessToken
        case invalidURL
        case networkError(Error)
        case apiError(statusCode: Int, message: String)
        case noData
        case mediaFileMissing

        var errorDescription: String? {
            switch self {
            case .invalidAccessToken:
                return "Invalid Facebook access token. Expected a Page Access Token."
            case .invalidURL:
                return "Failed to construct a valid API URL."
            case .networkError(let error):
                return "Network error: \(error.localizedDescription)"
            case .apiError(let statusCode, let message):
                return "API error (\(statusCode)): \(message)"
            case .noData:
                return "No data received from the server."
            case .mediaFileMissing:
                return "Media file missing — re-attach the media."
              }
          }
      }

    private let logger = Logger(subsystem: "com.socialmediamanager.facebook", category: "Publisher")
    private let graphAPIBase = "https://graph.facebook.com"

    private let mediaStore: MediaStore

    init(mediaStore: MediaStore = .shared) {
        self.mediaStore = mediaStore
    }

    func publish(post: SocialMediaPost, credentials: PlatformCredential) async throws -> PublicationResult {
        guard !credentials.accessToken.isEmpty else {
            return PublicationResult(platform: .facebook, post: post, status: .failed, error: "Invalid access token.")
          }

        let pageId = "me"

        if let imageItem = post.mediaItems.first(where: { $0.type == .image }),
           let size = mediaStore.size(of: imageItem.filename), size > 0 {
            guard let fileURL = mediaStore.url(for: imageItem.filename) else {
                return PublicationResult(
                    platform: .facebook,
                    post: post,
                    status: .failed,
                    error: "Media file missing — re-attach the media."
                 )
              }
            let postId = try await publishPhoto(pageId: pageId, accessToken: credentials.accessToken, fileURL: fileURL, caption: post.content)
            return PublicationResult(
                platform: .facebook,
                post: post,
                status: .published,
                postURL: "https://www.facebook.com/\(pageId)/posts/\(postId)"
             )
          } else if let videoItem = post.mediaItems.first(where: { $0.type == .video }),
                    let size = mediaStore.size(of: videoItem.filename), size > 0 {
            guard let fileURL = mediaStore.url(for: videoItem.filename) else {
                return PublicationResult(
                    platform: .facebook,
                    post: post,
                    status: .failed,
                    error: "Media file missing — re-attach the media."
                 )
              }
            let postId = try await publishVideo(pageId: pageId, accessToken: credentials.accessToken, fileURL: fileURL, description: post.content)
            return PublicationResult(
                platform: .facebook,
                post: post,
                status: .published,
                postURL: "https://www.facebook.com/\(pageId)/videos/\(postId)"
             )
          } else {
            guard post.mediaItems.isEmpty else {
                // Media was attached but no item resolved to a usable file;
                // fail honestly instead of silently publishing a text-only post.
                return PublicationResult(
                    platform: .facebook,
                    post: post,
                    status: .failed,
                    error: FacebookError.mediaFileMissing.errorDescription ?? "Media file missing — re-attach the media."
                 )
              }
            let postId = try await publishText(pageId: pageId, accessToken: credentials.accessToken, message: post.content)
            return PublicationResult(
                platform: .facebook,
                post: post,
                status: .published,
                postURL: "https://www.facebook.com/\(pageId)/posts/\(postId)"
             )
          }
      }

    private func publishText(pageId: String, accessToken: String, message: String) async throws -> String {
        let encodedMessage = message.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
        let encodedToken = accessToken.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
        let urlString = "\(graphAPIBase)/\(pageId)/feed?message=\(encodedMessage)&access_token=\(encodedToken)"
        guard let url = URL(string: urlString) else {
            throw FacebookError.invalidURL
          }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"

        let (data, response) = try await URLSession.shared.data(for: request)

        guard let httpResponse = response as? HTTPURLResponse else {
            throw FacebookError.apiError(statusCode: -1, message: "Unexpected response type")
          }

        guard (200...299).contains(httpResponse.statusCode) else {
            throw FacebookError.apiError(statusCode: httpResponse.statusCode, message: "Failed to publish text post")
          }

        // Parse post_id from response
        if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let postId = json["id"] as? String {
            logger.info("Published text post to Facebook (ID: \(postId))")
            return postId
         }

        throw FacebookError.noData
      }

    private func publishPhoto(pageId: String, accessToken: String, fileURL: URL, caption: String) async throws -> String {
        let urlString = "\(graphAPIBase)/\(pageId)/photos"
        guard let url = URL(string: urlString) else {
            throw FacebookError.invalidURL
          }

        let multipart = try MultipartBodyBuilder.build(
            textParts: [("caption", caption)],
            filePartName: "source",
            filePartFilename: "photo.jpg",
            fileContentType: "image/jpeg",
            sourceURL: fileURL)
        defer { try? FileManager.default.removeItem(at: multipart.url) }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue(multipart.contentType, forHTTPHeaderField: "Content-Type")
        request.setValue(accessToken, forHTTPHeaderField: "access_token")

        let (data, response) = try await URLSession.shared.upload(for: request, fromFile: multipart.url)

        guard let httpResponse = response as? HTTPURLResponse else {
            throw FacebookError.apiError(statusCode: -1, message: "Unexpected response type")
          }

        guard (200...299).contains(httpResponse.statusCode) else {
            if let responseString = String(data: data, encoding: .utf8) {
                throw FacebookError.apiError(statusCode: httpResponse.statusCode, message: responseString)
              }
            throw FacebookError.apiError(statusCode: httpResponse.statusCode, message: "Failed to upload photo")
          }

        // Parse post_id from response
        if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let postId = json["id"] as? String {
            logger.info("Published photo to Facebook (ID: \(postId))")
            return postId
         }

        throw FacebookError.noData
      }

    private func publishVideo(pageId: String, accessToken: String, fileURL: URL, description: String) async throws -> String {
        let uploadURL = "https://upload.facebook.com/\(pageId)/videos"
        guard let url = URL(string: uploadURL) else {
            throw FacebookError.invalidURL
          }

        let multipart = try MultipartBodyBuilder.build(
            textParts: [("description", description)],
            filePartName: "file",
            filePartFilename: "video.mp4",
            fileContentType: "video/mp4",
            sourceURL: fileURL)
        defer { try? FileManager.default.removeItem(at: multipart.url) }

        var uploadRequest = URLRequest(url: url)
        uploadRequest.httpMethod = "POST"
        uploadRequest.setValue(multipart.contentType, forHTTPHeaderField: "Content-Type")
        uploadRequest.setValue(accessToken, forHTTPHeaderField: "access_token")
        uploadRequest.setValue("0", forHTTPHeaderField: "upload_index")
        uploadRequest.setValue("final", forHTTPHeaderField: "upload_session_id")

        let (data, response) = try await URLSession.shared.upload(for: uploadRequest, fromFile: multipart.url)

        guard let httpResponse = response as? HTTPURLResponse, (200...299).contains(httpResponse.statusCode) else {
            throw FacebookError.apiError(statusCode: (response as? HTTPURLResponse)?.statusCode ?? -1, message: "Failed to upload video")
          }

        if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let videoId = json["id"] as? String {
            logger.info("Video uploaded with ID: \(videoId)")
            return videoId
          }

        throw FacebookError.noData
      }
}

//
//  TelegramPublisher.swift
//  SocialMediaManager
//
//  Created by D on 2025-11-21.
//

import Foundation
import os

class TelegramPublisher: PublishingService {

    enum TelegramError: Error, LocalizedError {
        case invalidBotToken
        case invalidChatId
        case invalidURL
        case networkError(Error)
        case apiError(String)
        case noData

        var errorDescription: String? {
            switch self {
            case .invalidBotToken:
                return "Invalid Telegram bot token."
            case .invalidChatId:
                return "Invalid Telegram chat ID."
            case .invalidURL:
                return "Failed to construct a valid API URL."
            case .networkError(let error):
                return "Network error: \(error.localizedDescription)"
            case .apiError(let message):
                return "API error: \(message)"
            case .noData:
                return "No data received from the server."
             }
          }
      }

    private let logger = Logger(subsystem: "com.socialmediamanager.telegram", category: "Publisher")

    private let mediaStore: MediaStore

    init(mediaStore: MediaStore = .shared) {
        self.mediaStore = mediaStore
    }

     @MainActor func publish(post: SocialMediaPost, credentials: PlatformCredential) async throws -> PublicationResult {
        let botToken = credentials.apiKey
        guard !botToken.isEmpty else {
            return PublicationResult(platform: .telegram, post: post, status: .failed, error: "Invalid bot token.")
          }
        guard let chatId = credentials.extra?["chatId"], !chatId.isEmpty else {
            return PublicationResult(platform: .telegram, post: post, status: .failed, error: "Invalid chat ID.")
          }

        if let imageItem = post.mediaItems.first(where: { $0.type == .image }),
           let size = mediaStore.size(of: imageItem.filename), size > 0,
           let fileURL = mediaStore.url(for: imageItem.filename) {
            let messageId = try await sendPhoto(
                token: botToken, chatId: chatId, fileURL: fileURL, caption: post.content)
            return PublicationResult(
                platform: .telegram, post: post, status: .published,
                postURL: "https://t.me/\(chatId)/\(messageId)")
        } else if post.mediaItems.contains(where: { $0.type == .image }) {
            return PublicationResult(
                platform: .telegram, post: post, status: .failed,
                error: "Media file missing — re-attach the image.")
        } else {
            // text-only (or video-only, matching today's semantics) — unchanged sendMessage path
            let messageId = try await sendMessage(token: botToken, chatId: chatId, text: post.content)
            return PublicationResult(
                platform: .telegram,
                post: post,
                status: .published,
                postURL: "https://t.me/\(chatId)/\(messageId)"
             )
          }
      }

    private func sendMessage(token: String, chatId: String, text: String) async throws -> String {
        let urlString = "https://api.telegram.org/bot\(token)/sendMessage"
        guard let url = URL(string: urlString) else { throw TelegramError.invalidURL }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.addValue("application/json", forHTTPHeaderField: "Content-Type")

        let body: [String: Any] = [
               "chat_id": chatId,
               "text": text
          ]

        do {
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
          } catch {
            throw TelegramError.networkError(error)
          }

        let (data, response) = try await URLSession.shared.data(for: request)

        guard let httpResponse = response as? HTTPURLResponse, httpResponse.statusCode == 200 else {
            throw TelegramError.apiError("Status code: \((response as? HTTPURLResponse)?.statusCode ?? -1)")
          }

        // Parse message_id from response
        if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let ok = json["ok"] as? Bool, ok,
           let result = json["result"] as? [String: Any],
           let messageId = result["message_id"] as? String {
            logger.info("Message sent to Telegram with ID: \(messageId)")
            return messageId
         }

        throw TelegramError.noData
      }

    /// Sends a photo to Telegram, streaming the image bytes from the media store.
    /// - Parameters:
    ///      - token: Bot token string.
    ///      - chatId: Target chat ID.
    ///      - fileURL: URL of the stored image file.
    ///      - caption: Caption text for the photo.
    private func sendPhoto(token: String, chatId: String, fileURL: URL, caption: String) async throws -> String {
        let urlString = "https://api.telegram.org/bot\(token)/sendPhoto"
        guard let url = URL(string: urlString) else { throw TelegramError.invalidURL }

        let multipart = try MultipartBodyBuilder.build(
            textParts: [("chat_id", chatId), ("caption", caption)],
            filePartName: "photo",
            filePartFilename: "image.jpg",
            fileContentType: "image/jpeg",
            sourceURL: fileURL)
        defer { try? FileManager.default.removeItem(at: multipart.url) }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue(multipart.contentType, forHTTPHeaderField: "Content-Type")

        let (data, response) = try await URLSession.shared.upload(for: request, fromFile: multipart.url)

        guard let httpResponse = response as? HTTPURLResponse, httpResponse.statusCode == 200 else {
            if let responseString = String(data: data, encoding: .utf8) {
                 throw TelegramError.apiError("Status code: \((response as? HTTPURLResponse)?.statusCode ?? -1), Response: \(responseString)")
              }
            throw TelegramError.apiError("Status code: \((response as? HTTPURLResponse)?.statusCode ?? -1)")
          }

        // Parse message_id from response
        if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let ok = json["ok"] as? Bool, ok,
           let result = json["result"] as? [String: Any],
           let messageId = result["message_id"] as? String {
            logger.info("Photo sent to Telegram with ID: \(messageId)")
            return messageId
         }

        throw TelegramError.noData
      }
}

//
//  TikTokPublisher.swift
//  SocialMediaManager
//
//  Created by D on 2025-11-21.
//

import Foundation
import os

// MARK: - TikTokPublisher

@MainActor
class TikTokPublisher: PublishingService {

    enum TikTokError: Error, LocalizedError {
        case invalidClientKey
        case invalidClientSecret
        case invalidAccessToken
        case invalidURL
        case networkError(Error)
        case apiError(statusCode: Int, message: String, requestId: String)
        case noData
        case missingUploadId

        var errorDescription: String? {
            switch self {
            case .invalidClientKey:
                return "Invalid TikTok Client Key."
            case .invalidClientSecret:
                return "Invalid TikTok Client Secret."
            case .invalidAccessToken:
                return "Invalid TikTok access token."
            case .invalidURL:
                return "Failed to construct a valid TikTok API URL."
            case .networkError(let error):
                return "Network error: \(error.localizedDescription)"
            case .apiError(let statusCode, let message, let requestId):
                return "API error (\(statusCode), req_id: \(requestId)): \(message)"
            case .noData:
                return "No data received from the server."
            case .missingUploadId:
                return "Media upload succeeded but no upload ID was returned."
             }
          }
      }

    private let logger = Logger(subsystem: "com.socialmediamanager.tiktok", category: "Publisher")
    private let apiBase = "https://open.tiktokapis.com"

    private let mediaStore: MediaStore

    init(mediaStore: MediaStore = .shared) {
        self.mediaStore = mediaStore
    }

    var supportedOptions: [PlatformOptionKind] { [.visibility] }

    /// TikTok Content Posting API privacy levels. Unlisted has no TikTok equivalent.
    static func privacyLevel(for visibility: Visibility) -> String {
        switch visibility {
        case .publicVisibility: return "PUBLIC_TO_EVERYONE"
        case .friends: return "MUTUAL_FOLLOW_FRIENDS"
        case .privateVisibility: return "SELF_ONLY"
        case .unlisted: return "SELF_ONLY"
        }
    }

    /// Builds the Content Posting API init body. `title` is included for video posts only,
    /// matching the previous hardcoded bodies.
    static func initRequestBody(
        description: String,
        title: String?,
        visibility: Visibility,
        videoInit: Bool
    ) -> [String: Any] {
        var postInfo: [String: Any] = [
            "description": description,
            "privacy_level": privacyLevel(for: visibility),
            "discoverable": false,
        ]
        if videoInit, let title {
            postInfo["title"] = title
        }
        return [
            "post_info": postInfo,
            videoInit ? "video_init" : "image_init": [:],
        ]
    }

    func publish(post: SocialMediaPost, credentials: PlatformCredential) async throws -> PublicationResult {
        guard !credentials.apiKey.isEmpty else {
            return PublicationResult(platform: .tikTok, post: post, status: .failed, error: "Invalid Client Key.")
          }
        guard let clientSecret = credentials.extra?["clientSecret"], !clientSecret.isEmpty else {
            return PublicationResult(platform: .tikTok, post: post, status: .failed, error: "Invalid Client Secret.")
          }
        guard !credentials.accessToken.isEmpty else {
            return PublicationResult(platform: .tikTok, post: post, status: .failed, error: "Invalid access token.")
          }

        let clientKey = credentials.apiKey
        let accessToken = credentials.accessToken

        if let videoItem = post.mediaItems.first(where: { $0.type == .video }),
           let size = mediaStore.size(of: videoItem.filename), size > 0 {
            let contentId = try await publishVideo(clientKey: clientKey, clientSecret: clientSecret, accessToken: accessToken, title: post.title, post: post)
            // TikTok video processing is async; poll for completion
            return try await pollForCompletion(
                platform: .tikTok,
                itemId: contentId,
                post: post,
                credentials: credentials,
                policy: .asyncPolling
              ) {
                try await self.checkContentStatus(clientKey: clientKey, accessToken: accessToken, contentId: contentId)
              }
          } else if let imageItem = post.mediaItems.first(where: { $0.type == .image }),
                    let size = mediaStore.size(of: imageItem.filename), size > 0 {
            let contentId = try await publishImage(clientKey: clientKey, clientSecret: clientSecret, accessToken: accessToken, caption: post.content, post: post)
            return PublicationResult(
                platform: .tikTok,
                post: post,
                status: .published,
                postURL: "https://www.tiktok.com/@\(contentId)"
             )
          } else {
            return PublicationResult(
                platform: .tikTok,
                post: post,
                status: .failed,
                error: "TikTok requires media content. Provide an image or video."
             )
          }
      }

    private func hmacSHA256(key: Data, message: String) -> String {
        let hash = HMAC_SHA256.hmac(key: key.bytes, message: message.utf8.map { UInt8($0) })
        return hash.map { String(format: "%02x", $0) }.joined()
       }

    private func generateJWT(clientKey: String, clientSecret: String) -> String? {
        let header: [String: Any] = ["alg": "HS256", "typ": "JWT"]
        let now = Int(Date().timeIntervalSince1970)
        let payload: [String: Any] = [
               "client_key": clientKey,
               "exp": now + 1800,
               "jti": UUID().uuidString
           ]

        guard let headerData = try? JSONSerialization.data(withJSONObject: header),
              let payloadData = try? JSONSerialization.data(withJSONObject: payload) else {
            return nil
          }

        let base64Header = headerData.base64EncodedString()
        let base64Payload = payloadData.base64EncodedString()
        let signingInput = "\(base64Header).\(base64Payload)"
        let credentialString = "\(clientKey):\(clientSecret)"
        guard let keyData = credentialString.data(using: .utf8) else { return nil }
        let signature = hmacSHA256(key: keyData, message: signingInput)
        return "\(signingInput).\(signature)"
       }

    private func publishVideo(clientKey: String, clientSecret: String, accessToken: String, title: String, post: SocialMediaPost) async throws -> String {
          _ = generateJWT(clientKey: clientKey, clientSecret: clientSecret)

        guard let url = URL(string: "https://open.tiktokapis.com/v2/post/publish/content/feed/init/") else { throw TikTokError.invalidURL }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let visibility = post.selection(for: .tikTok)?.visibility ?? .privateVisibility
        request.httpBody = try JSONSerialization.data(
            withJSONObject: Self.initRequestBody(
                description: post.content, title: post.title,
                visibility: visibility, videoInit: true))

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse, (200...299).contains(httpResponse.statusCode) else {
            throw TikTokError.apiError(statusCode: (response as? HTTPURLResponse)?.statusCode ?? -1, message: "Failed to init video upload", requestId: "")
          }

        // Parse content_id / post_id from response
        if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let data = json["data"] as? [String: Any],
           let postInfo = data["post_info"] as? [String: Any],
           let postId = postInfo["post_id"] as? String {
            logger.info("Video upload initiated for TikTok with post_id: \(postId)")
            return postId
         }

        throw TikTokError.noData
      }

    private func publishImage(clientKey: String, clientSecret: String, accessToken: String, caption: String, post: SocialMediaPost) async throws -> String {
          _ = generateJWT(clientKey: clientKey, clientSecret: clientSecret)

        guard let url = URL(string: "https://open.tiktokapis.com/v2/post/publish/content/feed/init/") else { throw TikTokError.invalidURL }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let visibility = post.selection(for: .tikTok)?.visibility ?? .privateVisibility
        request.httpBody = try JSONSerialization.data(
            withJSONObject: Self.initRequestBody(
                description: caption, title: nil,
                visibility: visibility, videoInit: false))

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse, (200...299).contains(httpResponse.statusCode) else {
            throw TikTokError.apiError(statusCode: (response as? HTTPURLResponse)?.statusCode ?? -1, message: "Failed to init image upload", requestId: "")
          }

        if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let data = json["data"] as? [String: Any],
           let postInfo = data["post_info"] as? [String: Any],
           let postId = postInfo["post_id"] as? String {
            logger.info("Image upload initiated for TikTok with post_id: \(postId)")
            return postId
         }

        throw TikTokError.noData
      }

    private func publishText(clientKey: String, clientSecret: String, accessToken: String, text: String) async throws -> String {
        throw TikTokError.apiError(statusCode: 400, message: "TikTok requires media content. Provide an image or video.", requestId: "")
      }

    /// Checks if TikTok content publish has completed.
    /// Returns (isComplete, postURL) tuple.
    private func checkContentStatus(clientKey: String, accessToken: String, contentId: String) async throws -> (isComplete: Bool, postURL: String?) {
        let urlString = "https://open.tiktokapis.com/v2/post/publish/content/feed/status/get/"
        guard let url = URL(string: urlString) else {
            throw TikTokError.invalidURL
          }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        let requestBody: [String: Any] = [
            "post_info": [
                "post_id": contentId,
                "publish_type": "post"
            ]
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: requestBody)

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse, (200...299).contains(httpResponse.statusCode) else {
            throw TikTokError.apiError(statusCode: (response as? HTTPURLResponse)?.statusCode ?? -1, message: "Failed to check content status", requestId: "")
          }

        if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let data = json["data"] as? [String: Any],
           let postStatus = data["post_status"] as? [String: Any],
           let postingState = postStatus["posting_state"] as? String {
            if postingState == "POST_SUCCESS" {
                return (true, "https://www.tiktok.com/@\(contentId)")
             }
            // Still processing or failed
            if postingState == "POST_FAILED" {
                throw TikTokError.apiError(statusCode: 0, message: "TikTok publish failed: \(postingState)", requestId: "")
             }
            return (false, nil)
         }

        return (false, nil)
      }
}

// MARK: - Pure Swift HMAC-SHA256

private extension Data {
    var bytes: [UInt8] { Array(self.map { UInt8($0) }) }
}

private struct HMAC_SHA256 {
    static let blockCount = 64

    static func hmac(key: [UInt8], message: [UInt8]) -> [UInt8] {
        var key = key
        if key.count > blockCount {
            key = SHA256.hash(data: key)
          }
        while key.count < blockCount { key.append(0) }

        let ipad = key.map { $0 ^ 0x36 }
        let opad = key.map { $0 ^ 0x5c }
        let innerHash = SHA256.hash(data: ipad + message)
        return SHA256.hash(data: opad + innerHash)
       }
}

private struct SHA256 {
    static func rotateRight(_ value: UInt32, _ count: UInt32) -> UInt32 {
          (value >> count) | (value << (32 - count))
       }

    static func hash(data: [UInt8]) -> [UInt8] {
        var hash = [UInt32(0x6a09e667), UInt32(0xbb67ae85), UInt32(0x3c6ef372), UInt32(0xa54ff53a), UInt32(0x510e527f), UInt32(0x9b05688c), UInt32(0x1f83d9ab), UInt32(0x5be0cd19)]
        var msg = data
        let len = UInt64(msg.count) * 8
        msg.append(0x80)
        while msg.count % 64 != 56 { msg.append(0) }
        for byte in len.bytes8 { msg.append(byte) }

        for chunk in msg.chunked(into: 64) {
            compress(&hash, chunk)
          }
        return hash.flatMap { [$0.bigEndian.bytes4] }.flatMap { $0 }
       }

    static func compress(_ hash: inout [UInt32], _ message: [UInt8]) {
        var w = [UInt32](repeating: 0, count: 64)
        for i in 0..<16 {
            w[i] = UInt32(message[4*i]) << 24 | UInt32(message[4*i+1]) << 16 | UInt32(message[4*i+2]) << 8 | UInt32(message[4*i+3])
          }
        for i in 16..<64 {
            let s0 = rotateRight(w[i-15], 7) ^ rotateRight(w[i-15], 18) ^ (w[i-15] >> UInt32(3))
            let s1 = rotateRight(w[i-2], 17) ^ rotateRight(w[i-2], 19) ^ (w[i-2] >> UInt32(10))
            w[i] = w[i-16] &+ s0 &+ w[i-7] &+ s1
          }

        var a = hash[0], b = hash[1], c = hash[2], d = hash[3]
        var e = hash[4], f = hash[5], g = hash[6], h = hash[7]
        let K: [UInt32] = [
              0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
              0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
              0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
              0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
              0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
              0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
              0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
              0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2
          ]

        for i in 0..<64 {
            let s1 = rotateRight(e, UInt32(6)) ^ rotateRight(e, UInt32(11)) ^ rotateRight(e, UInt32(25))
            let ch = (e & f) ^ (~e & g)
            let temp1 = h &+ s1 &+ ch &+ UInt32(K[i]) &+ w[i]
            let s0 = rotateRight(a, UInt32(2)) ^ rotateRight(a, UInt32(13)) ^ rotateRight(a, UInt32(22))
            let maj = (a & b) ^ (a & c) ^ (b & c)
            let temp2 = s0 &+ maj

            h = g; g = f; f = e; e = d &+ temp1; d = c; c = b; b = a; a = temp1 &+ temp2
          }

        hash[0] &+= a; hash[1] &+= b; hash[2] &+= c; hash[3] &+= d
        hash[4] &+= e; hash[5] &+= f; hash[6] &+= g; hash[7] &+= h
       }
}

private extension UInt32 {
    var bytes4: [UInt8] {
          [UInt8(self >> 24), UInt8((self >> 16) & 0xff), UInt8((self >> 8) & 0xff), UInt8(self & 0xff)]
       }
}

private extension UInt64 {
    var bytes8: [UInt8] {
          [UInt8(self >> 56), UInt8((self >> 48) & 0xff), UInt8((self >> 40) & 0xff), UInt8(self >> 32),
         UInt8((self >> 24) & 0xff), UInt8((self >> 16) & 0xff), UInt8((self >> 8) & 0xff), UInt8(self & 0xff)]
       }
}

private extension Array {
    func chunked(into size: Int) -> [[Element]] {
        var chunks: [[Element]] = []
        for i in stride(from: 0, to: count, by: size) {
            chunks.append(Array(self[i..<Swift.min(i + size, count)]))
          }
        return chunks
       }
}

// MARK: - Data extensions

extension Data {
    func base64String() -> String {
        var result = base64EncodedString()
        result = result.components(separatedBy: CharacterSet.newlines).joined()
        result = result.components(separatedBy: CharacterSet.whitespaces).joined()
        return result
       }
}

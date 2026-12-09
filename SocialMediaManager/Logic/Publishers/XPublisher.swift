//
//  XPublisher.swift
//  SocialMediaManager
//
//  Created by D on 2025-11-21.
//

import Foundation
import os

// MARK: - XPublisher

@MainActor
class XPublisher: PublishingService {

    enum XError: Error, LocalizedError {
        case invalidApiKey
        case invalidAPISecret
        case invalidAccessToken
        case invalidAccessSecret
        case invalidURL
        case networkError(Error)
        case apiError(statusCode: Int, message: String)
        case noData

        var errorDescription: String? {
            switch self {
            case .invalidApiKey:
                return "Invalid X API key."
            case .invalidAPISecret:
                return "Invalid X API key secret."
            case .invalidAccessToken:
                return "Invalid X access token."
            case .invalidAccessSecret:
                return "Invalid X access token secret."
            case .invalidURL:
                return "Failed to construct a valid API URL."
            case .networkError(let error):
                return "Network error: \(error.localizedDescription)"
            case .apiError(let statusCode, let message):
                return "API error (\(statusCode)): \(message)"
            case .noData:
                return "No data received from the server."
             }
         }
     }

    private let logger = Logger(subsystem: "com.socialmediamanager.x", category: "Publisher")

    func publish(post: SocialMediaPost, credentials: PlatformCredential) async throws -> PublicationResult {
        guard !credentials.apiKey.isEmpty else {
            return PublicationResult(platform: .x, post: post, status: .failed, error: "Invalid API key.")
          }
        guard let apiSecret = credentials.extra?["apiSecret"], !apiSecret.isEmpty else {
            return PublicationResult(platform: .x, post: post, status: .failed, error: "Invalid API key secret.")
          }
        guard !credentials.accessToken.isEmpty else {
            return PublicationResult(platform: .x, post: post, status: .failed, error: "Invalid access token.")
          }
        guard let accessSecret = credentials.extra?["accessSecret"], !accessSecret.isEmpty else {
            return PublicationResult(platform: .x, post: post, status: .failed, error: "Invalid access token secret.")
          }

        let apiKey = credentials.apiKey
        guard let tweetId = try? await publishTweet(apiKey: apiKey, apiSecret: apiSecret,
                               accessToken: credentials.accessToken,
                               accessSecret: accessSecret, text: post.content) else {
            return PublicationResult(platform: .x, post: post, status: .failed, error: "Failed to publish tweet.")
          }

        return PublicationResult(
            platform: .x,
            post: post,
            status: .published,
            postURL: "https://x.com/status/\(tweetId)"
         )
      }

    private func publishTweet(apiKey: String, apiSecret: String,
                              accessToken: String, accessSecret: String,
                              text: String) async throws -> String? {
        let nonce = UUID().uuidString
        let timestamp = String(Int(Date().timeIntervalSince1970))

        let signature = buildOAuthSignature(
            method: "POST", url: "https://api.twitter.com/2/tweets",
            apiKey: apiKey, apiSecret: apiSecret,
            accessToken: accessToken, accessSecret: accessSecret,
            nonce: nonce, timestamp: timestamp, parameters: ["text": text]
         )

        let authHeader = buildAuthHeader(
            apiKey: apiKey, nonce: nonce, timestamp: timestamp,
            signature: signature, accessToken: accessToken, accessSecret: accessSecret
         )

        guard let url = URL(string: "https://api.twitter.com/2/tweets") else { throw XError.invalidURL }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(authHeader, forHTTPHeaderField: "Authorization")
        request.httpBody = try JSONSerialization.data(withJSONObject: ["text": text])

        let (data, response) = try await URLSession.shared.data(for: request)

        guard let httpResponse = response as? HTTPURLResponse else {
            throw XError.apiError(statusCode: -1, message: "Unexpected response type")
         }

        guard (200...299).contains(httpResponse.statusCode) else {
            if let responseString = String(data: data, encoding: .utf8) {
                throw XError.apiError(statusCode: httpResponse.statusCode, message: responseString)
              }
            throw XError.apiError(statusCode: httpResponse.statusCode, message: "Failed to create tweet")
          }

        if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let tweetId = json["id"] as? String {
            logger.info("Tweet posted with ID: \(tweetId)")
            return tweetId
         }

        return nil
      }

    private func hmacSHA1(key: Data, message: String) -> String {
        let hash = HMAC_SHA1.hmac(key: key.bytes, message: message.utf8.map { UInt8($0) })
        return hash.map { String(format: "%02x", $0) }.joined()
     }

    private func buildOAuthSignature(method: String, url: String, apiKey: String, apiSecret: String,
                                     accessToken: String, accessSecret: String,
                                     nonce: String, timestamp: String,
                                     parameters: [String: String]) -> String {
        var paramPairs = parameters.map { "\($0.key)=\($0.value.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? $0.value)" }
        paramPairs.append("oauth_consumer_key=\(apiKey.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? apiKey)")
        paramPairs.append("oauth_nonce=\(nonce.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? nonce)")
        paramPairs.append("oauth_signature_method=HMAC-SHA1")
        paramPairs.append("oauth_timestamp=\(timestamp)")
        paramPairs.append("oauth_token=\(accessToken.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? accessToken)")
        paramPairs.append("oauth_version=1.0")
        paramPairs.sort()

        let parameterString = paramPairs.joined(separator: "&")
        let urlComponents = URLComponents(string: url)
        let encodedBase = (urlComponents?.host ?? "").addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
        let signBase = "\(method.uppercased())&\(encodedBase)&\(parameterString.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? parameterString)"

        let signingKey = "\(apiKey.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? apiKey)&\(accessSecret.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? accessSecret)"
        guard let keyData = signingKey.data(using: .utf8) else { return "" }
        return hmacSHA1(key: keyData, message: signBase)
     }

    private func buildAuthHeader(apiKey: String, nonce: String, timestamp: String,
                                 signature: String, accessToken: String, accessSecret: String) -> String {
        let encodedSignature = signature.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
        return "OAuth oauth_consumer_key=\"\(apiKey)\", oauth_nonce=\"\(nonce)\", oauth_signature=\"\(encodedSignature)\", oauth_signature_method=\"HMAC-SHA1\", oauth_timestamp=\"\(timestamp)\", oauth_token=\"\(accessToken)\", oauth_version=\"1.0\""
     }
}

// MARK: - Pure Swift HMAC-SHA1

private extension Data {
    var bytes: [UInt8] { Array(self.map { UInt8($0) }) }
}

private struct HMAC_SHA1 {
    static let blockCount = 64

    static func hmac(key: [UInt8], message: [UInt8]) -> [UInt8] {
        var key = key
        if key.count > blockCount {
            key = SHA1.hash(data: key)
         }
        while key.count < blockCount { key.append(0) }

        let ipad = key.map { $0 ^ 0x36 }
        let opad = key.map { $0 ^ 0x5c }
        let innerHash = SHA1.hash(data: ipad + message)
        return SHA1.hash(data: opad + innerHash)
     }
}

private struct SHA1 {
    static func rotateLeft(_ value: UInt32, _ count: UInt32) -> UInt32 {
         (value << count) | (value >> (32 - count))
     }

    static func hash(data: [UInt8]) -> [UInt8] {
        var hash = [UInt32(0x67452301), UInt32(0xefcdab89), UInt32(0x98badcfe), UInt32(0x10325476), UInt32(0xc3d2e1f0)]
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
        var w = [UInt32](repeating: 0, count: 80)
        for i in 0..<16 {
            w[i] = UInt32(message[4*i]) << 24 | UInt32(message[4*i+1]) << 16 | UInt32(message[4*i+2]) << 8 | UInt32(message[4*i+3])
         }
        for i in 16..<80 {
            w[i] = rotateLeft(w[i-3] ^ w[i-8] ^ w[i-14] ^ w[i-16], 1)
         }

        var a = hash[0], b = hash[1], c = hash[2], d = hash[3], e = hash[4]
        let K: [UInt32] = [
             UInt32(0x5a827999), UInt32(0x6ed9eba1), UInt32(0x8f1bbcdc), UInt32(0xca62c1d6)
         ]

        for i in 0..<80 {
            let f: UInt32
            let k: UInt32 = UInt32(K[i])
            switch i {
            case 0...19:  f = (b & c) | (~b & d)
            case 20...39: f = b ^ c ^ d
            case 40...59: f = (b & c) | (b & d) | (c & d)
            default:      f = b ^ c ^ d
             }
            let temp = rotateLeft(a, 5) &+ f &+ e &+ k &+ w[i]
            e = d; d = c; c = rotateLeft(b, 30); b = a; a = temp
         }

        hash[0] &+= a; hash[1] &+= b; hash[2] &+= c; hash[3] &+= d; hash[4] &+= e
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

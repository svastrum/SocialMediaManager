//
//  PlatformCredential.swift
//  SocialMediaManager
//
//  Created by D on 2025-11-20.
//

import Foundation

struct PlatformCredential: Codable, Sendable {
    var accessToken: String = ""
    var refreshToken: String = ""
    var expiresAt: Date? = nil
    var oauthToken: String = ""
    var oauthTokenSecret: String = ""
    var apiKey: String = ""
    var extra: [String: String]? = nil

    var isEmpty: Bool {
        accessToken.isEmpty && refreshToken.isEmpty
              && oauthToken.isEmpty && oauthTokenSecret.isEmpty
              && apiKey.isEmpty
     }

    init(apiKey: String) {
        self.apiKey = apiKey
     }

    func encodeToKeychainData() -> Data? {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return try? encoder.encode(self)
     }

    static func decode(from data: Data) -> PlatformCredential? {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(PlatformCredential.self, from: data)
     }
}

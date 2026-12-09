//
//  S3SigV4.swift
//  SocialMediaManager
//
//  Created by D on 2026-12-06.
//

import CommonCrypto
import CryptoKit
import Foundation

/// AWS Signature Version 4 for S3-compatible PUT/DELETE requests.
/// Pure functions; verified against a known vector (see tests).
enum S3SigV4 {
    struct Parameters: Sendable {
        var accessKeyID: String
        var secretAccessKey: String
        var region: String
        var service: String = "s3"
    }

    static func authorization(
        method: String,
        url: URL,
        payloadHash: String,
        parameters: Parameters,
        date: Date,
        signedHeaders: [String] = ["host"]
    ) -> [String: String] {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd'T'HHmmss'Z'"
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.locale = Locale(identifier: "en_US_POSIX")
        let amzDate = formatter.string(from: date)
        let datestamp = String(amzDate.prefix(8))

        let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        let path = components?.percentEncodedPath.isEmpty == false
            ? components!.percentEncodedPath : "/"
        let query = (components?.queryItems ?? [])
            .sorted { ($0.name, $0.value ?? "") < ($1.name, $1.value ?? "") }
            .map { item in
                let name = item.name.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? item.name
                let value = (item.value ?? "").addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""
                return "\(name)=\(value)"
            }
            .joined(separator: "&")
        let host = components?.host ?? ""
        let signedHeaderLine = signedHeaders.joined(separator: ";")
        let canonicalRequest = [
            method, path, query, "host:\(host)\n", signedHeaderLine, payloadHash,
        ].joined(separator: "\n")

        let scope = "\(datestamp)/\(parameters.region)/\(parameters.service)/aws4_request"
        let stringToSign = [
            "AWS4-HMAC-SHA256", amzDate, scope, sha256Hex(Data(canonicalRequest.utf8)),
        ].joined(separator: "\n")

        var key = Data(("AWS4" + parameters.secretAccessKey).utf8)
        key = hmac(key: key, message: datestamp)
        key = hmac(key: key, message: parameters.region)
        key = hmac(key: key, message: parameters.service)
        key = hmac(key: key, message: "aws4_request")
        let signature = hmacHex(key: key, message: stringToSign)

        return [
            "x-amz-date": amzDate,
            "x-amz-content-sha256": payloadHash,
            "Authorization": "AWS4-HMAC-SHA256 Credential=\(parameters.accessKeyID)/\(scope), "
                + "SignedHeaders=\(signedHeaderLine), Signature=\(signature)",
        ]
    }

    static func sha256Hex(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    /// Streaming SHA256 over a file in fixed-size chunks — bounded memory, unlike
    /// the one-shot CryptoKit hash. CommonCrypto's incremental API is used because
    /// CryptoKit offers no Update/Final stepping.
    static func sha256Hex(fileURL: URL, chunkSize: Int = 1_048_576) throws -> String {
        guard let handle = try? FileHandle(forReadingFrom: fileURL) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        defer { try? handle.close() }

        var context = CC_SHA256_CTX()
        CC_SHA256_Init(&context)
        while true {
            let chunk = handle.readData(ofLength: chunkSize)
            if chunk.isEmpty { break }
            chunk.withUnsafeBytes { raw in
                guard let base = raw.bindMemory(to: UInt8.self).baseAddress else { return }
                CC_SHA256_Update(&context, base, CC_LONG(chunk.count))
            }
        }
        var digest = [UInt8](repeating: 0, count: Int(CC_SHA256_DIGEST_LENGTH))
        CC_SHA256_Final(&digest, &context)
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    static func hmac(key: Data, message: String) -> Data {
        let symmetricKey = SymmetricKey(data: key)
        return HMAC<SHA256>.authenticationCode(for: Data(message.utf8), using: symmetricKey)
            .withUnsafeBytes { Data($0) }
    }

    static func hmacHex(key: Data, message: String) -> String {
        // The signature is the hex of the HMAC digest itself — not a hash of it.
        hmac(key: key, message: message).map { String(format: "%02x", $0) }.joined()
    }
}
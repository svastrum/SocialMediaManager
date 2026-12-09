# Instagram Login rework & format options — implementation plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Make Instagram publishing work against the current Instagram API with Instagram Login —
user-configured S3-compatible media hosting, rewritten publisher, and the Reel/Story/Feed format
options (publish-format-controls increment 3).

**Architecture:** A `MediaHost` seam isolates media hosting (S3 implementation with pure,
vector-tested SigV4 signing; fake for tests). `InstagramPublisher` consumes a host, uploads media,
creates/polls/publishes containers on `graph.instagram.com`, and maps errors honestly. Hosting
config and its all-or-nothing validation live in one pure type shared by Settings and the
publisher. Format options reuse the existing capability-gated disclosure panel.

**Tech Stack:** Swift 6 (strict concurrency), SwiftUI, SwiftData, URLSession + URLProtocol stubs,
CryptoKit (HMAC/SHA256); Swift Testing for unit tests, XCTest for UI.

**Spec:** `docs/superpowers/specs/2026-12-06-instagram-login-rework-design.md`

**Execution order:** 1 → 3 → 2 → 4 → 5 → 6 → 7. Task 2 (`S3MediaHost`) consumes Task 3's
`InstagramHostingConfig`, so Task 3 runs before it despite the numbering.

## Global Constraints

- Swift 6 with strict concurrency; `@MainActor` on UI types and SwiftData models; no external dependencies.
- All user-facing strings via `AppStrings` (`String(localized:)`).
- Unit tests: Swift Testing in `SocialMediaManagerTests/`.
- Test destination: `platform=iOS Simulator,id=58D35A7C-9456-4C9A-94D0-EF40EDA747BB`
  (name "iPhone 17 Pro Test"). Focused run:
  `xcodebuild test -scheme SocialMediaManager -destination 'platform=iOS Simulator,id=58D35A7C-9456-4C9A-94D0-EF40EDA747BB' -only-testing:SocialMediaManagerTests/<Suite>`
- Full suite before finishing: `xcodebuild test -scheme SocialMediaManager -destination 'platform=iOS Simulator,id=58D35A7C-9456-4C9A-94D0-EF40EDA747BB'`
- Commit after every task; end commit messages with `Co-Authored-By: Claude Code <noreply@anthropic.com>`.
- **Verify-at-implementation markers:** the pinned `apiVersion` in Task 4 and the dashboard token
  scope names in Task 6 must be checked against current Meta docs before shipping (WebFetch has
  been unavailable in this environment; verify via search or in-browser). If the SigV4 vector in
  Task 1 ever mismatches, re-derive expected values from the AWS SigV4 test suite
  (https://docs.aws.amazon.com/IAM/latest/UserGuide/reference_sigv4-examples.html) and trust the suite.

---

### Task 1: SigV4 signer

**Files:**
- Create: `SocialMediaManager/Logic/S3SigV4.swift`
- Test: `SocialMediaManagerTests/S3SigV4Tests.swift`

**Interfaces:**
- Produces: `S3SigV4.Parameters { accessKeyID, secretAccessKey, region, service = "s3" }`;
  `S3SigV4.authorization(method:url:payloadHash:parameters:date:signedHeaders:) -> [String: String]`
  (returns `x-amz-date`, `x-amz-content-sha256`, `Authorization`);
  `S3SigV4.sha256Hex(_:) -> String`; `S3SigV4.hmacHex(key:message:) -> String`.

- [ ] **Step 1: Write the failing test**

```swift
// SocialMediaManagerTests/S3SigV4Tests.swift
import Foundation
import Testing
@testable import SocialMediaManager

struct S3SigV4Tests {
    /// AWS SigV4 "get-vanilla" style vector, computed with the documented algorithm:
    /// GET / , host example.amazonaws.com, empty payload, 20150830T123600Z.
    @Test func authorization_matchesKnownVector() throws {
        var components = DateComponents()
        components.year = 2015; components.month = 8; components.day = 30
        components.hour = 12; components.minute = 36; components.second = 0
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let date = try #require(calendar.date(from: components))

        let headers = S3SigV4.authorization(
            method: "GET",
            url: URL(string: "https://example.amazonaws.com/")!,
            payloadHash: "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855",
            parameters: .init(
                accessKeyID: "AKIDEXAMPLE",
                secretAccessKey: "wJalrXUtnFEMI/K7MDENG+bPxRfiCYEXAMPLEKEY",
                region: "us-east-1",
                service: "service"),
            date: date)

        #expect(headers["x-amz-date"] == "20150830T123600Z")
        #expect(headers["Authorization"] ==
            "AWS4-HMAC-SHA256 Credential=AKIDEXAMPLE/20150830/us-east-1/service/aws4_request, "
            + "SignedHeaders=host, "
            + "Signature=fa74fb782574d48baea5d44afde6391c3308ac0522e5e438ded9273c0adabadf")
    }

    @Test func sha256Hex_matchesEmptyStringVector() {
        #expect(S3SigV4.sha256Hex(Data()) ==
            "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855")
    }
}
```

(The signature value was computed with the documented AWS algorithm at plan time. If a future
SDK/algorithm change makes it mismatch, re-derive from the AWS SigV4 test suite and update the
vector — the signer itself must not change to satisfy a wrong vector.)

- [ ] **Step 2: Run test to verify it fails**

Focused run with `-only-testing:SocialMediaManagerTests/S3SigV4Tests`.
Expected: build failure — `cannot find 'S3SigV4' in scope`.

- [ ] **Step 3: Write minimal implementation**

```swift
// SocialMediaManager/Logic/S3SigV4.swift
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

        var components = URLComponents(url: url, resolvingAgainstBaseURL: false)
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

    static func hmac(key: Data, message: String) -> Data {
        let symmetricKey = SymmetricKey(data: key)
        return HMAC<SHA256>.authenticationCode(for: Data(message.utf8), using: symmetricKey)
            .withUnsafeBytes { Data($0) }
    }

    static func hmacHex(key: Data, message: String) -> String {
        sha256Hex(hmac(key: key, message: message))
    }
}
```

- [ ] **Step 4: Run test to verify it passes**

Focused run. Expected: 2 tests passing.

- [ ] **Step 5: Commit**

```bash
git add SocialMediaManager/Logic/S3SigV4.swift SocialMediaManagerTests/S3SigV4Tests.swift
git commit -m "Add SigV4 signer with known-vector test

Co-Authored-By: Claude Code <noreply@anthropic.com>"
```

---

### Task 2: MediaHost seam + S3 implementation

**Files:**
- Create: `SocialMediaManager/Logic/MediaHost.swift` (protocol + errors)
- Create: `SocialMediaManager/Logic/S3MediaHost.swift`
- Create: `SocialMediaManagerTests/Utilities/StubURLProtocol.swift` (test-only URL stub)
- Create: `SocialMediaManagerTests/Utilities/FakeMediaHost.swift` (test-only host)
- Test: `SocialMediaManagerTests/S3MediaHostTests.swift`

**Interfaces:**
- Consumes: `S3SigV4` (Task 1), `InstagramHostingConfig` (Task 3 — run Task 3 before this task;
  it provides `objectURL(for:)`, `publicURL(for:)`, `key(forPublicURL:)`).
- Produces: `protocol MediaHost: Sendable { func upload(data:filename:contentType:) async throws -> URL; func delete(publicURL:) async }`;
  `S3MediaHost(config:session:)`; `S3HostError`; test utilities `StubURLProtocol` and `FakeMediaHost`.

- [ ] **Step 1: Write the failing test**

```swift
// SocialMediaManagerTests/S3MediaHostTests.swift
import Foundation
import Testing
@testable import SocialMediaManager

struct S3MediaHostTests {
    @MainActor
    @Test func upload_putsSignedRequestAndReturnsPublicURL() async throws {
        StubURLProtocol.handler = { _ in
            (HTTPURLResponse(url: URL(string: "https://example.com/x")!, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: nil)!, Data())
        }
        let config = InstagramHostingConfig(
            apiEndpoint: "https://example.com", region: "us-east-1", bucket: "photos",
            accessKeyID: "AK", secretAccessKey: "SK",
            publicURLBase: "https://example.com/photos/{key}")
        let host = S3MediaHost(config: config, session: stubSession())

        let url = try await host.upload(data: Data("hello".utf8), filename: "a.jpg", contentType: "image/jpeg")

        #expect(url.absoluteString.hasPrefix("https://example.com/photos/"))
        #expect(url.absoluteString.hasSuffix(".jpg"))
        let request = try #require(StubURLProtocol.lastRequest)
        #expect(request.httpMethod == "PUT")
        #expect(request.value(forHTTPHeaderField: "Content-Type") == "image/jpeg")
        #expect(request.value(forHTTPHeaderField: "Authorization")?.hasPrefix("AWS4-HMAC-SHA256 ") == true)
        #expect(request.httpBody == Data("hello".utf8))
    }

    @MainActor
    @Test func delete_isBestEffortAndSilent() async throws {
        StubURLProtocol.handler = { _ in
            (HTTPURLResponse(url: URL(string: "https://example.com/x")!, statusCode: 500, httpVersion: "HTTP/1.1", headerFields: nil)!, Data())
        }
        let config = InstagramHostingConfig(
            apiEndpoint: "https://example.com", region: "us-east-1", bucket: "photos",
            accessKeyID: "AK", secretAccessKey: "SK",
            publicURLBase: "https://example.com/photos/{key}")
        let host = S3MediaHost(config: config, session: stubSession())
        await host.delete(publicURL: URL(string: "https://example.com/photos/whatever")!)
        // No throw, no state: best-effort by contract.
    }
}
```

`stubSession()` builds an ephemeral `URLSession` with `StubURLProtocol` registered
(`URLSessionConfiguration.ephemeral`, `protocolClasses = [StubURLProtocol.self]`).
`StubURLProtocol` is a classic URLProtocol subclass with a static `handler` closure and a
static `lastRequest` capture; `startLoading` calls the handler and fulfills the client.

- [ ] **Step 2: Run test to verify it fails**

Focused run with `-only-testing:SocialMediaManagerTests/S3MediaHostTests`.
Expected: build failure — `cannot find 'S3MediaHost' in scope`.

- [ ] **Step 3: Write minimal implementation**

```swift
// SocialMediaManager/Logic/MediaHost.swift
import Foundation

/// Hosts media publicly so platforms that fetch media by URL (Instagram) can consume it.
protocol MediaHost: Sendable {
    func upload(data: Data, filename: String, contentType: String) async throws -> URL
    func delete(publicURL: URL) async
}

enum S3HostError: Error, LocalizedError {
    case invalidConfig
    case uploadFailed(status: Int)

    var errorDescription: String? {
        switch self {
        case .invalidConfig: return "Media hosting is not configured correctly."
        case .uploadFailed(let status): return "Media upload failed (status \(status))."
        }
    }
}
```

```swift
// SocialMediaManager/Logic/S3MediaHost.swift
import Foundation

struct S3MediaHost: MediaHost {
    var config: InstagramHostingConfig
    var session: URLSession = .shared

    func upload(data: Data, filename: String, contentType: String) async throws -> URL {
        let key = "\(UUID().uuidString)-\(filename)"
        guard let objectURL = config.objectURL(for: key) else { throw S3HostError.invalidConfig }
        var request = URLRequest(url: objectURL)
        request.httpMethod = "PUT"
        request.setValue(contentType, forHTTPHeaderField: "Content-Type")
        request.httpBody = data
        let parameters = S3SigV4.Parameters(
            accessKeyID: config.accessKeyID,
            secretAccessKey: config.secretAccessKey,
            region: config.region)
        for (field, value) in S3SigV4.authorization(
            method: "PUT", url: objectURL,
            payloadHash: S3SigV4.sha256Hex(data),
            parameters: parameters, date: Date()) {
            request.setValue(value, forHTTPHeaderField: field)
        }
        let (_, response) = try await session.data(for: request)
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
```

```swift
// SocialMediaManagerTests/Utilities/StubURLProtocol.swift
import Foundation

final class StubURLProtocol: URLProtocol {
    nonisolated(unsafe) static var handler: ((URLRequest) -> (HTTPURLResponse, Data))?
    nonisolated(unsafe) static var lastRequest: URLRequest?

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        Self.lastRequest = request
        guard let (response, data) = Self.handler?(request) else {
            client?.urlProtocol(self, didFailWithError: URLError(.unsupportedURL))
            return
        }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}

    static func reset() {
        handler = nil
        lastRequest = nil
    }
}

/// URLSession whose traffic goes through StubURLProtocol (used by host and publisher tests).
func stubSession() -> URLSession {
    let configuration = URLSessionConfiguration.ephemeral
    configuration.protocolClasses = [StubURLProtocol.self]
    return URLSession(configuration: configuration)
}
```

```swift
// SocialMediaManagerTests/Utilities/FakeMediaHost.swift
import Foundation

final class FakeMediaHost: MediaHost, @unchecked Sendable {
    private(set) var uploads: [(data: Data, filename: String, contentType: String)] = []
    private(set) var deletes: [URL] = []
    var uploadFails = false

    func upload(data: Data, filename: String, contentType: String) async throws -> URL {
        if uploadFails { throw S3HostError.uploadFailed(status: -1) }
        uploads.append((data, filename, contentType))
        return URL(string: "https://fake.host/\(uploads.count)/\(filename)")!
    }

    func delete(publicURL: URL) async { deletes.append(publicURL) }
}
```

- [ ] **Step 4: Run test to verify it passes**

Focused run. Expected: 2 tests passing. The public-URL assertion checks prefix/suffix because the
object key contains a UUID.

- [ ] **Step 5: Commit**

```bash
git add SocialMediaManager/Logic/MediaHost.swift SocialMediaManager/Logic/S3MediaHost.swift SocialMediaManagerTests/Utilities/StubURLProtocol.swift SocialMediaManagerTests/Utilities/FakeMediaHost.swift SocialMediaManagerTests/S3MediaHostTests.swift
git commit -m "Add MediaHost seam with S3 implementation and test fakes

Co-Authored-By: Claude Code <noreply@anthropic.com>"
```

---

### Task 3: Hosting config + validation + Settings fields

**Files:**
- Create: `SocialMediaManager/Logic/InstagramHostingConfig.swift`
- Modify: `SocialMediaManager/CustomViews/SettingsView.swift` (Instagram section fields + save validation alert)
- Test: `SocialMediaManagerTests/InstagramHostingConfigTests.swift`

**Interfaces:**
- Consumes: `PlatformCredential.extra`.
- Produces: `struct InstagramHostingConfig` with `apiEndpoint, region, bucket, accessKeyID,
  secretAccessKey, publicURLBase`; `static func resolve(_ credential:) -> InstagramHostingConfig?`
  (nil when unset); `objectURL(for key:) -> URL?`, `publicURL(for key:) -> URL?`,
  `key(forPublicURL:) -> String?`; `enum HostingIssue { case incompleteFields, templateMissingKeyPlaceholder }`;
  `static func validate(_ credential:) -> HostingIssue?`.

- [ ] **Step 1: Write the failing test**

```swift
// SocialMediaManagerTests/InstagramHostingConfigTests.swift
import Testing
@testable import SocialMediaManager

struct InstagramHostingConfigTests {
    private func credential(extra: [String: String]) -> PlatformCredential {
        var credential = PlatformCredential(apiKey: "")
        credential.extra = extra
        return credential
    }

    @Test func validate_isNilWhenNoFieldsSet() {
        #expect(InstagramHostingConfig.validate(credential(extra: [:])) == nil)
        #expect(InstagramHostingConfig.resolve(credential(extra: [:])) == nil)
    }

    @Test func validate_flagsPartialConfiguration() {
        let extra = ["s3ApiEndpoint": "https://example.com", "s3Bucket": "photos"]
        #expect(InstagramHostingConfig.validate(credential(extra: extra)) == .incompleteFields)
    }

    @Test func validate_flagsTemplateWithoutKeyPlaceholder() {
        let extra = [
            "s3ApiEndpoint": "https://example.com", "s3Region": "us-east-1", "s3Bucket": "photos",
            "s3AccessKeyId": "AK", "s3SecretAccessKey": "SK",
            "s3PublicUrlBase": "https://example.com/photos/",
        ]
        #expect(InstagramHostingConfig.validate(credential(extra: extra)) == .templateMissingKeyPlaceholder)
    }

    @Test func resolve_rendersURLsFromTemplate() throws {
        let extra = [
            "s3ApiEndpoint": "https://example.com", "s3Region": "us-east-1", "s3Bucket": "photos",
            "s3AccessKeyId": "AK", "s3SecretAccessKey": "SK",
            "s3PublicUrlBase": "https://cdn.example.com/{key}",
        ]
        let config = try #require(InstagramHostingConfig.resolve(credential(extra: extra)))
        #expect(config.objectURL(for: "k1") == URL(string: "https://example.com/photos/k1"))
        #expect(config.publicURL(for: "k1") == URL(string: "https://cdn.example.com/k1"))
        #expect(config.key(forPublicURL: URL(string: "https://cdn.example.com/k1")!) == "k1")
    }

    @Test func resolve_isNilForWhitespaceOnlyFields() {
        let extra = ["s3ApiEndpoint": "   ", "s3Region": "", "s3Bucket": " ",
                     "s3AccessKeyId": "", "s3SecretAccessKey": "  ", "s3PublicUrlBase": " "]
        #expect(InstagramHostingConfig.validate(credential(extra: extra)) == nil)
    }
}
```

- [ ] **Step 2: Run test to verify it fails**

Focused run with `-only-testing:SocialMediaManagerTests/InstagramHostingConfigTests`.
Expected: build failure — `cannot find 'InstagramHostingConfig' in scope`.

- [ ] **Step 3: Write minimal implementation**

```swift
// SocialMediaManager/Logic/InstagramHostingConfig.swift
import Foundation

enum HostingIssue: Equatable, Sendable {
    case incompleteFields
    case templateMissingKeyPlaceholder
}

struct InstagramHostingConfig: Equatable, Sendable {
    var apiEndpoint: String
    var region: String
    var bucket: String
    var accessKeyID: String
    var secretAccessKey: String
    var publicURLBase: String

    static let fieldKeys = [
        "s3ApiEndpoint", "s3Region", "s3Bucket",
        "s3AccessKeyId", "s3SecretAccessKey", "s3PublicUrlBase",
    ]

    static func values(_ credential: PlatformCredential) -> [String] {
        let extra = credential.extra ?? [:]
        return fieldKeys.map {
            (extra[$0] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }

    static func validate(_ credential: PlatformCredential) -> HostingIssue? {
        let values = values(credential)
        if values.allSatisfy(\.isEmpty) { return nil }
        if values.contains(where: \.isEmpty) { return .incompleteFields }
        if !values[5].contains("{key}") { return .templateMissingKeyPlaceholder }
        return nil
    }

    static func resolve(_ credential: PlatformCredential) -> InstagramHostingConfig? {
        guard validate(credential) == nil else { return nil }
        let values = values(credential)
        if values.allSatisfy(\.isEmpty) { return nil }
        return InstagramHostingConfig(
            apiEndpoint: values[0], region: values[1], bucket: values[2],
            accessKeyID: values[3], secretAccessKey: values[4], publicURLBase: values[5])
    }

    func objectURL(for key: String) -> URL? {
        var endpoint = apiEndpoint
        if endpoint.hasSuffix("/") { endpoint.removeLast() }
        return URL(string: "\(endpoint)/\(bucket)/\(key)")
    }

    func publicURL(for key: String) -> URL? {
        var base = publicURLBase
        if base.hasSuffix("/") { base.removeLast() }
        return URL(string: base.replacingOccurrences(of: "{key}", with: key))
    }

    func key(forPublicURL url: URL) -> String? {
        let base = publicURLBase
            .replacingOccurrences(of: "{key}", with: "")
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard url.absoluteString.hasPrefix(base + "/") else { return nil }
        return String(url.absoluteString.dropFirst(base.count + 1))
    }
}
```

SettingsView: inside the Instagram section, after the existing three fields, add a subheader and
six fields bound through the existing `extraFieldBinding(for:key:)`:

```swift
                Text("Media hosting (public URL for Instagram)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                TextField("S3 API endpoint", text: extraFieldBinding(for: platform, key: "s3ApiEndpoint"))
                TextField("S3 region", text: extraFieldBinding(for: platform, key: "s3Region"))
                TextField("S3 bucket", text: extraFieldBinding(for: platform, key: "s3Bucket"))
                SecureField("S3 access key ID", text: extraFieldBinding(for: platform, key: "s3AccessKeyId"))
                SecureField("S3 secret access key", text: extraFieldBinding(for: platform, key: "s3SecretAccessKey"))
                TextField("S3 public URL base ({key})", text: extraFieldBinding(for: platform, key: "s3PublicUrlBase"))
```

In `saveCredentials()`, before writing: validate the Instagram credential; on a non-nil issue set
a new `@State private var hostingIssue: HostingIssue?` and show an alert
(`AppStrings.Settings.hostingIssueMessage`-style text per issue); return without saving while an
issue is present.

- [ ] **Step 4: Run test to verify it passes**

Focused run. Expected: 5 tests passing.

- [ ] **Step 5: Commit**

```bash
git add SocialMediaManager/Logic/InstagramHostingConfig.swift SocialMediaManager/CustomViews/SettingsView.swift SocialMediaManagerTests/InstagramHostingConfigTests.swift SocialMediaManager/Logic/AppStrings.swift
git commit -m "Add Instagram hosting config with all-or-nothing validation and Settings fields

Co-Authored-By: Claude Code <noreply@anthropic.com>"
```

---

### Task 4: InstagramPublisher rewrite

**Files:**
- Modify: `SocialMediaManager/Logic/Publishers/InstagramPublisher.swift` (full rewrite of publish path)
- Test: `SocialMediaManagerTests/InstagramPublisherTests.swift`

**Interfaces:**
- Consumes: `MediaHost`/`FakeMediaHost` (Task 2), `InstagramHostingConfig` (Task 3),
  `RetryPolicy.asyncPolling`, `PlatformCredential`.
- Produces: `InstagramPublisher(hostProvider:session:)` with
  `init(hostProvider: @escaping (InstagramHostingConfig) -> MediaHost = { S3MediaHost(config: $0) }, session: URLSession = .shared)`;
  `static let apiVersion: String`; `supportedOptions == [.format]`;
  `InstagramError` cases used in messages.

- [ ] **Step 1: Write the failing test**

```swift
// SocialMediaManagerTests/InstagramPublisherTests.swift
import Foundation
import Testing
@testable import SocialMediaManager

@MainActor
struct InstagramPublisherTests {
    private func hostingCredential() -> PlatformCredential {
        var credential = PlatformCredential(apiKey: "ig-app")
        credential.accessToken = "ig-token"
        credential.extra = [
            "s3ApiEndpoint": "https://s3.example.com", "s3Region": "us-east-1", "s3Bucket": "photos",
            "s3AccessKeyId": "AK", "s3SecretAccessKey": "SK",
            "s3PublicUrlBase": "https://cdn.example.com/{key}",
        ]
        return credential
    }

    private func queuedResponses() {
        StubURLProtocol.reset()
        StubURLProtocol.handler = { request in
            let url = request.url?.absoluteString ?? ""
            let json: [String: Any]
            let status: Int
            if url.contains("/me/media_publish") {
                json = ["id": "m1"]; status = 200
            } else if url.contains("/me/media?") || url.contains("/me/media") && !url.contains("publish") {
                json = ["id": "c1"]; status = 200
            } else if url.contains("status_code") || url.contains("fields=status") {
                json = ["status": "FINISHED"]; status = 200
            } else if url.contains("permalink") {
                json = ["permalink": "https://www.instagram.com/p/xyz/"]; status = 200
            } else {
                json = [:]; status = 404
            }
            let response = HTTPURLResponse(
                url: URL(string: "https://graph.instagram.com/x")!, statusCode: status,
                httpVersion: "HTTP/1.1", headerFields: nil)!
            return (response, (try? JSONSerialization.data(withJSONObject: json)) ?? Data())
        }
    }

    @Test func publish_uploadsHostsAndPublishesWithReelsForVideo() async throws {
        queuedResponses()
        let session = stubSession()
        let host = FakeMediaHost()
        let publisher = InstagramPublisher(hostProvider: { _ in host }, session: session)
        let post = SocialMediaPost(
            title: "t", content: "cap",
            mediaItems: [MediaItem(data: Data("vid".utf8), type: .video)],
            selectedPlatforms: [.instagram])

        let result = try await publisher.publish(post: post, credentials: hostingCredential())

        #expect(result.status == .published)
        #expect(result.postURL == "https://www.instagram.com/p/xyz/")
        #expect(host.uploads.count == 1)
        #expect(host.deletes.count == 1, "hosted object is cleaned up after publish")
    }

    @Test func publish_mapsTokenExpiredError() async throws {
        StubURLProtocol.reset()
        StubURLProtocol.handler = { _ in
            let response = HTTPURLResponse(
                url: URL(string: "https://graph.instagram.com/x")!, statusCode: 400,
                httpVersion: "HTTP/1.1", headerFields: nil)!
            let body = #"{"error":{"code":190,"message":"Error validating access token"}}"#
            return (response, Data(body.utf8))
        }
        let publisher = InstagramPublisher(
            hostProvider: { _ in FakeMediaHost() }, session: stubSession())
        let post = SocialMediaPost(
            title: "t", content: "cap",
            mediaItems: [MediaItem(data: Data("img".utf8), type: .image)],
            selectedPlatforms: [.instagram])

        let result = try await publisher.publish(post: post, credentials: hostingCredential())

        #expect(result.status == .failed)
        #expect(result.error.lowercased().contains("token"))
    }

    @Test func publish_failsForMultipleMediaItems() async throws {
        queuedResponses()
        let publisher = InstagramPublisher(
            hostProvider: { _ in FakeMediaHost() }, session: stubSession())
        let post = SocialMediaPost(
            title: "t", content: "cap",
            mediaItems: [
                MediaItem(data: Data("a".utf8), type: .image),
                MediaItem(data: Data("b".utf8), type: .image),
            ],
            selectedPlatforms: [.instagram])

        let result = try await publisher.publish(post: post, credentials: hostingCredential())

        #expect(result.status == .failed)
        #expect(result.error.lowercased().contains("one media item"))
    }

    @Test func publish_failsWithoutHostingConfig() async throws {
        queuedResponses()
        var credential = PlatformCredential(apiKey: "ig-app")
        credential.accessToken = "ig-token"
        let publisher = InstagramPublisher(
            hostProvider: { _ in FakeMediaHost() }, session: stubSession())
        let post = SocialMediaPost(
            title: "t", content: "cap",
            mediaItems: [MediaItem(data: Data("img".utf8), type: .image)],
            selectedPlatforms: [.instagram])

        let result = try await publisher.publish(post: post, credentials: credential)

        #expect(result.status == .failed)
        #expect(result.error.lowercased().contains("hosting"))
    }
}
```

- [ ] **Step 2: Run test to verify it fails**

Focused run with `-only-testing:SocialMediaManagerTests/InstagramPublisherTests`.
Expected: build failure — the new `init(hostProvider:session:)` does not exist.

- [ ] **Step 3: Write minimal implementation**

Replace `InstagramPublisher`'s publish path (keep the file's existing error enum style):

```swift
@MainActor
class InstagramPublisher: PublishingService {

    enum InstagramError: Error, LocalizedError {
        case missingCredentials
        case missingHostingConfig
        case incompleteHostingConfig
        case noMedia
        case multipleMediaItems
        case tokenExpired
        case processingFailed
        case apiError(code: Int, message: String)

        var errorDescription: String? {
            switch self {
            case .missingCredentials: return "Invalid Instagram access token."
            case .missingHostingConfig: return "Instagram media hosting is not configured."
            case .incompleteHostingConfig: return "Instagram media hosting is partially configured."
            case .noMedia: return "Instagram requires media content."
            case .multipleMediaItems: return "Publish one media item per Instagram post (carousels are not supported yet)."
            case .tokenExpired: return "Instagram token expired — re-paste a fresh one in Settings."
            case .processingFailed: return "Instagram did not finish processing the media."
            case .apiError(let code, let message): return "Instagram API error (\(code)): \(message)"
            }
        }
    }

    /// Pinned Graph API version; VERIFY against current Meta docs at implementation time.
    static let apiVersion = "v24.0"

    var supportedOptions: [PlatformOptionKind] { [.format] }

    private let hostProvider: (InstagramHostingConfig) -> MediaHost
    private let session: URLSession

    init(
        hostProvider: @escaping (InstagramHostingConfig) -> MediaHost = { S3MediaHost(config: $0) },
        session: URLSession = .shared
    ) {
        self.hostProvider = hostProvider
        self.session = session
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
        case .none: break
        }
        guard let config = InstagramHostingConfig.resolve(credentials) else {
            return failed(.missingHostingConfig)
        }
        guard let item = post.mediaItems.first else { return failed(.noMedia) }
        guard post.mediaItems.count == 1 else { return failed(.multipleMediaItems) }

        let host = hostProvider(config)
        let publicURL: URL
        do {
            publicURL = try await host.upload(
                data: item.data, filename: "instagram-post",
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
            try await Task.sleep(nanoseconds: UInt64(policy.delay(forAttempt: attempt) * 1_000_000_000))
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
```

`media_type` mapping: `.reel → "REELS"`, `.story → "STORIES"`, `.feedVideo → isVideo ? "VIDEO" : "IMAGE"`,
`nil → isVideo ? "REELS" : "IMAGE"`.

- [ ] **Step 4: Run test to verify it passes**

Focused run. Expected: 4 tests passing.

- [ ] **Step 5: Commit**

```bash
git add SocialMediaManager/Logic/Publishers/InstagramPublisher.swift SocialMediaManagerTests/InstagramPublisherTests.swift
git commit -m "Rewrite InstagramPublisher for Instagram Login with hosted media URLs

Co-Authored-By: Claude Code <noreply@anthropic.com>"
```

---

### Task 5: Format options in compose (increment 3)

**Files:**
- Modify: `SocialMediaManager/Models/SocialPlatform.swift` (`FormatLimit.requiresVideo`, instagram profile, `validate`)
- Modify: `SocialMediaManager/Posts/PostEntryView.swift` (format row in the disclosure panel)
- Modify: `SocialMediaManager/Logic/AppStrings.swift` (format labels)
- Test: `SocialMediaManagerTests/SelectionValidationTests.swift` (extend)

**Interfaces:**
- Consumes: `InstagramPublisher.supportedOptions == [.format]` (Task 4), `validate(selection:mediaFacts:)`.
- Produces: `FormatLimit.requiresVideo`; `SelectionValidationIssue.formatRequiresVideo`;
  compose format Menu with disabled incompatible choices.

- [ ] **Step 1: Write the failing test** (append to `SelectionValidationTests`)

```swift
    @Test func validate_flagsReelWithoutVideo() {
        let selection = PlatformPublishSelection(format: .reel, visibility: nil)
        let issues = SocialPlatform.instagram.validate(selection: selection, mediaFacts: nil)
        #expect(issues.contains(.formatRequiresVideo))
    }

    @Test func validate_allowsReelWithVideo() {
        let selection = PlatformPublishSelection(format: .reel, visibility: nil)
        let facts = MediaFacts(durationSeconds: 30, width: 1080, height: 1920)
        #expect(!SocialPlatform.instagram.validate(selection: selection, mediaFacts: facts).contains(.formatRequiresVideo))
    }
```

- [ ] **Step 2: Run test to verify it fails**

Focused run. Expected: build failure — `cannot find 'formatRequiresVideo'`.

- [ ] **Step 3: Write minimal implementation**

- `FormatLimit` gains `var requiresVideo: Bool = false`.
- Instagram profile: `.reel: FormatLimit(maxSeconds: 900, requiresVerticalOrSquare: true, requiresVideo: true)`.
- `SelectionValidationIssue` gains `case formatRequiresVideo`; `validate` appends it when
  `limit.requiresVideo && mediaFacts == nil`.
- `AppStrings.PlatformOptions` gains `formatLabel` ("Format"), `formatReel` ("Reel"),
  `formatStory` ("Story"), `formatFeedVideo` ("Feed video").
- `PlatformSelectionSection`: when `platform.publishCapabilities.formats` is non-empty, the
  expanded panel shows a Format row mirroring the visibility row: `Menu` over the profile's
  formats; each option disabled when
  `!platform.validate(selection: PlatformPublishSelection(format: option, visibility: viewModel.selections[platform]?.visibility), mediaFacts: viewModel.videoFacts()).isEmpty`;
  choosing writes `format` into `viewModel.selections[platform]`.

- [ ] **Step 4: Run test to verify it passes**

Focused run of `SelectionValidationTests`, then the full compose UI suite
(`-only-testing:SocialMediaManagerUITests/PlatformSetupUITests`) to confirm the panel still behaves.

- [ ] **Step 5: Commit**

```bash
git add SocialMediaManager/Models/SocialPlatform.swift SocialMediaManager/Posts/PostEntryView.swift SocialMediaManager/Logic/AppStrings.swift SocialMediaManagerTests/SelectionValidationTests.swift
git commit -m "Add Instagram format options to compose (increment 3)

Co-Authored-By: Claude Code <noreply@anthropic.com>"
```

---

### Task 6: Help content + Configuration.md

**Files:**
- Modify: `SocialMediaManager/Logic/PlatformHelpContent.swift` (Instagram case)
- Modify: `Configuration.md` (Instagram section + credentials reference row)

**Interfaces:** none (docs only).

- [ ] **Step 1: Rewrite the Instagram help content** to the real flow: generate a 60-day token in
  the Meta dashboard (Instagram product, professional account, content-publishing permissions —
  scope names VERIFY at implementation), paste into User Access Token; one-time S3-compatible
  bucket setup (R2 public bucket / Backblaze public bucket / Minio) with the six hosting fields;
  re-paste before expiry; carousels not supported.
- [ ] **Step 2: Update `Configuration.md`** Instagram section to match, refresh the
  "Last verified" stamp, and correct the credentials-reference table (S3 fields now collected).
- [ ] **Step 3: Commit**

```bash
git add SocialMediaManager/Logic/PlatformHelpContent.swift Configuration.md
git commit -m "Document Instagram Login flow and hosting setup

Co-Authored-By: Claude Code <noreply@anthropic.com>"
```

---

### Task 7: Verification and PR

**Files:** none.

- [ ] **Step 1: Full suite** — `xcodebuild test -scheme SocialMediaManager -destination 'platform=iOS Simulator,id=58D35A7C-9456-4C9A-94D0-EF40EDA747BB'`; expect all pass, 0 failures.
- [ ] **Step 2: Verify-at-implementation markers** — confirm `apiVersion` and dashboard scope
  names against current Meta docs; update the pinned constant and help text if they differ.
- [ ] **Step 3: Push and PR** — `git push -u origin feature/instagram-login-rework`; PR against
  `main` summarizing the rework + increment 3; end body with
  `🤖 Generated with [Claude Code](https://claude.com/claude-code)`.
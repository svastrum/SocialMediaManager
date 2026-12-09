# YouTube OAuth rework Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Replace the API-key-only YouTube publisher with a working OAuth 2.0 upload flow (system-browser PKCE consent, silent refresh, resumable upload, processing-status poll) and activate YouTube's visibility picker.

**Architecture:** A new `GoogleOAuthCoordinator` (Logic layer) owns the PKCE consent flow and token exchange/refresh; the rewritten `YouTubePublisher` consumes `PlatformCredential`'s existing `accessToken`/`refreshToken`/`expiresAt` fields and the new `extra["oauthClientId"]`. Settings gains a Client ID field + Connect button. No external dependencies — `AuthenticationServices` and `CryptoKit` are system frameworks.

**Tech Stack:** Swift 6 (strict concurrency), SwiftUI, AuthenticationServices (ASWebAuthenticationSession), CryptoKit (SHA256), Swift Testing, XCTest UI tests, xcodebuild.

**Spec:** `docs/superpowers/specs/2026-12-06-youtube-oauth-rework-design.md`

**Execution order:** 1 → 2 → 3 → 4 → 5 → 6 → 7.

## Global Constraints

- No external dependencies — system frameworks only (AuthenticationServices, CryptoKit, Foundation).
- Swift 6 strict concurrency; UI and publisher types are `@MainActor`.
- All user-facing strings go through `AppStrings` (`String(localized:)`) or `String(localized:)` in help content.
- Network-stubbed tests MUST live inside the serialized outer suite `StubbedNetworkSuite` (in `SocialMediaManagerTests/StubbedNetworkTests.swift`) — `StubURLProtocol`'s handler/lastRequest are static and Swift Testing runs separate suites in parallel.
- TDD: write each failing test first and watch it fail for the expected reason before implementing.
- Test command: `xcodebuild test -scheme SocialMediaManager -destination 'platform=iOS Simulator,id=58D35A7C-9456-4C9A-94D0-EF40EDA747BB'` (add `-only-testing:SocialMediaManagerTests/<Suite>` filters while iterating). Full suite = Task 7.
- App bundle ID (for docs and the iOS OAuth client): `com.azona.productivity.SocialMediaManager`.
- Commit messages end with `Co-Authored-By: Claude Code <noreply@anthropic.com>`.
- The PR body ends with `🤖 Generated with [Claude Code](https://claude.com/claude-code)`.
- Never delete a stacked PR's base branch (this increment is a single PR against `main`).

## Verify-at-implementation markers (spec open items)

These need a real Google account or a manual device run; they are NOT checkable headlessly.
Record their status in the PR body (Task 7):

1. Whether `youtube.upload` alone suffices for `videos.list` status polling (if confirmed, drop `youtube.read-only` from `youtubeScopes`).
2. Whether Google's iOS-type client accepts the runtime-derived reverse-client-ID redirect with only the bundle ID configured.
3. Whether `access_type=offline` + `prompt=consent` reliably returns a `refresh_token`.
4. Whether `Content-Type: video/mp4` is accepted for `.mov` sources (expected yes — YouTube transcodes).
5. Unverified-app restrictions: until the consent screen passes verification, only test users can connect.

## File Structure

| File | Responsibility | Task |
|---|---|---|
| Create `SocialMediaManager/Logic/GoogleOAuthCoordinator.swift` | PKCE consent (pure helpers + `runConsent`), error type | 1 |
| (same file) | `GoogleTokenBundle`, `exchangeCode`, `refresh`, `connect` | 2 |
| Create `SocialMediaManagerTests/GoogleOAuthCoordinatorTests.swift` | Pure-helper + fake-consent-runner tests | 1 |
| Modify `SocialMediaManagerTests/StubbedNetworkTests.swift` | Add nested `GoogleOAuthTokenTests` suite | 2 |
| Rewrite `SocialMediaManager/Logic/Publishers/YouTubePublisher.swift` | Helpers, guards, resumable upload, refresh retry, poll | 3 |
| Create `SocialMediaManagerTests/YouTubePublisherTests.swift` | Pure-helper + guard tests | 3 |
| Modify `SocialMediaManagerTests/StubbedNetworkTests.swift` | Add nested `YouTubePublisherFlowTests` suite | 3 |
| Modify `SocialMediaManagerTests/SupportedOptionsTests.swift` | YouTube → `[.visibility]` | 3 |
| Modify `SocialMediaManager/Models/SocialPlatform.swift` | `requiredCredentials` for `.youTube` | 4 |
| Modify `SocialMediaManagerTests/SocialPlatformConfigurationTests.swift` | Fixtures + connection test | 4 |
| Modify `SocialMediaManager/Logic/AppStrings.swift` | YouTube Settings strings | 5 |
| Modify `SocialMediaManager/CustomViews/SettingsView.swift` | Client ID field, Connect button, status, alert | 5 |
| Modify `SocialMediaManagerUITests/PlatformSetupUITests.swift` | OAuth controls presence test | 5 |
| Modify `SocialMediaManager/Logic/PlatformHelpContent.swift` | YouTube help rewrite | 6 |
| Modify `SocialMediaManagerUITests/PlatformSetupUITests.swift` | Help-test intro string update | 6 |
| Modify `Configuration.md` | Section 1 + credentials table rewrite | 6 |

---

### Task 1: GoogleOAuthCoordinator — pure helpers and consent

**Files:**
- Create: `SocialMediaManager/Logic/GoogleOAuthCoordinator.swift`
- Create: `SocialMediaManagerTests/GoogleOAuthCoordinatorTests.swift`

**Interfaces:**
- Consumes: nothing (first task).
- Produces (Task 2 builds on these):
  - `struct GoogleOAuthError: Error, LocalizedError` with cases `invalidClientID`, `consentFailed(String)`, `stateMismatch`, `providerError(String)`, `tokenExchangeFailed(String)`, `missingCallbackURL`.
  - `@MainActor final class GoogleOAuthCoordinator` with statics `youtubeScopes: String`, `reverseClientIDScheme(clientID:) -> String?`, `redirectURI(clientID:) -> String?`, `base64URL(_ data: Data) -> String`, `makeVerifier(randomBytes: [UInt8]) -> String`, `codeChallenge(forVerifier: String) -> String`, `buildAuthURL(clientID:state:codeChallenge:redirectURI:scopes:) -> URL?`, `parseCallback(_ url: URL, expectedState: String) throws -> String`; instance `init(consentRunner:session:randomBytes:)` and `func runConsent(clientID: String) async throws -> (code: String, verifier: String)`.
  - `typealias ConsentRunner = @MainActor (URL, String) async throws -> URL`.

- [ ] **Step 1: Write the failing tests**

Create `SocialMediaManagerTests/GoogleOAuthCoordinatorTests.swift`:

```swift
//
//  GoogleOAuthCoordinatorTests.swift
//  SocialMediaManagerTests
//
//  Created by D on 2026-12-06.
//

import Foundation
import Testing
@testable import SocialMediaManager

struct GoogleOAuthCoordinatorTests {
    private let clientID = "1234567890-abc123.apps.googleusercontent.com"

    // MARK: Pure helpers

    @Test func reverseClientIDScheme_derivesFromGoogleClientID() {
        #expect(GoogleOAuthCoordinator.reverseClientIDScheme(clientID: clientID)
                == "com.googleusercontent.apps.1234567890-abc123")
    }

    @Test func reverseClientIDScheme_rejectsNonGoogleClientID() {
        #expect(GoogleOAuthCoordinator.reverseClientIDScheme(clientID: "my-random-id") == nil)
        #expect(GoogleOAuthCoordinator.reverseClientIDScheme(clientID: "") == nil)
        #expect(GoogleOAuthCoordinator.reverseClientIDScheme(clientID: "https://evil.com") == nil)
    }

    @Test func redirectURI_usesSchemeWithOAuth2RedirectPath() {
        #expect(GoogleOAuthCoordinator.redirectURI(clientID: clientID)
                == "com.googleusercontent.apps.1234567890-abc123:/oauth2redirect")
    }

    @Test func makeVerifier_base64urlEncodesWithoutPadding() {
        #expect(GoogleOAuthCoordinator.makeVerifier(randomBytes: [0xDE, 0xBD, 0xF7]) == "3r33")
        let long = GoogleOAuthCoordinator.makeVerifier(randomBytes: Array(0..<64))
        #expect(long.count >= 43 && long.count <= 128)
        #expect(!long.contains("+") && !long.contains("/") && !long.contains("="))
    }

    @Test func codeChallenge_matchesRFC7636Vector() {
        // RFC 7636 Appendix B: verifier -> S256 challenge.
        let verifier = "dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk"
        #expect(GoogleOAuthCoordinator.codeChallenge(forVerifier: verifier)
                == "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM")
    }

    @Test func buildAuthURL_containsRequiredParameters() throws {
        let url = try #require(GoogleOAuthCoordinator.buildAuthURL(
            clientID: clientID, state: "st4te", codeChallenge: "ch9",
            redirectURI: "com.googleusercontent.apps.1234567890-abc123:/oauth2redirect"))
        #expect(url.host == "accounts.google.com")
        #expect(url.path == "/o/oauth2/v2/auth")
        let query = Dictionary(
            uniqueKeysWithValues: (URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? [])
                .compactMap { $0.value.map { ($0.name, $0) } })
        #expect(query["client_id"] == clientID)
        #expect(query["response_type"] == "code")
        #expect(query["code_challenge"] == "ch9")
        #expect(query["code_challenge_method"] == "S256")
        #expect(query["access_type"] == "offline")
        #expect(query["prompt"] == "consent")
        #expect(query["state"] == "st4te")
        #expect(query["scope"] == GoogleOAuthCoordinator.youtubeScopes)
    }

    @Test func parseCallback_returnsCodeWhenStateMatches() throws {
        let callback = URL(string: "com.googleusercontent.apps.1234567890-abc123:/oauth2redirect?code=abc123&state=st4te")!
        #expect(try GoogleOAuthCoordinator.parseCallback(callback, expectedState: "st4te") == "abc123")
    }

    @Test func parseCallback_throwsOnStateMismatch() {
        let callback = URL(string: "com.googleusercontent.apps.1234567890-abc123:/oauth2redirect?code=abc&state=other")!
        #expect(throws: GoogleOAuthError.self) {
            _ = try GoogleOAuthCoordinator.parseCallback(callback, expectedState: "st4te")
        }
    }

    @Test func parseCallback_throwsOnProviderError() {
        let callback = URL(string: "com.googleusercontent.apps.1234567890-abc123:/oauth2redirect?error=access_denied&state=st4te")!
        #expect(throws: GoogleOAuthError.self) {
            _ = try GoogleOAuthCoordinator.parseCallback(callback, expectedState: "st4te")
        }
    }

    @Test func parseCallback_throwsWhenCodeMissing() {
        let callback = URL(string: "com.googleusercontent.apps.1234567890-abc123:/oauth2redirect?state=st4te")!
        #expect(throws: GoogleOAuthError.self) {
            _ = try GoogleOAuthCoordinator.parseCallback(callback, expectedState: "st4te")
        }
    }

    // MARK: runConsent with a fake consent runner

    @Test func runConsent_usesDerivedSchemeAndReturnsCode() async throws {
        final class Capture: @unchecked Sendable {
            var url: URL?
            var scheme: String?
        }
        let capture = Capture()
        let coordinator = GoogleOAuthCoordinator(
            consentRunner: { url, scheme in
                capture.url = url
                capture.scheme = scheme
                let state = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                    .queryItems?.first { $0.name == "state" }?.value ?? ""
                return URL(string: "com.googleusercontent.apps.1234567890-abc123:/oauth2redirect?code=code9&state=\(state)")!
            },
            randomBytes: { [0x01, 0x02] })

        let (code, verifier) = try await coordinator.runConsent(clientID: clientID)

        #expect(code == "code9")
        #expect(verifier == GoogleOAuthCoordinator.makeVerifier(randomBytes: [0x01, 0x02]))
        #expect(capture.scheme == "com.googleusercontent.apps.1234567890-abc123")
    }

    @Test func runConsent_throwsForInvalidClientID() async throws {
        let coordinator = GoogleOAuthCoordinator(consentRunner: { _, _ in
            URL(string: "https://example.com")!
        })
        await #expect(throws: GoogleOAuthError.self) {
            _ = try await coordinator.runConsent(clientID: "not-a-google-id")
        }
    }
}
```

- [ ] **Step 2: Run tests to verify they fail**

Run: `xcodebuild test -scheme SocialMediaManager -destination 'platform=iOS Simulator,id=58D35A7C-9456-4C9A-94D0-EF40EDA747BB' -only-testing:SocialMediaManagerTests/GoogleOAuthCoordinatorTests 2>&1 | tail -20`
Expected: BUILD FAILURE — `cannot find 'GoogleOAuthCoordinator' in scope`.

- [ ] **Step 3: Write the implementation**

Create `SocialMediaManager/Logic/GoogleOAuthCoordinator.swift`:

```swift
//
//  GoogleOAuthCoordinator.swift
//  SocialMediaManager
//
//  Created by D on 2026-12-06.
//
//  OAuth 2.0 (PKCE) for Google installed apps, hand-rolled per the project's
//  no-dependencies rule. Google's docs:
//  https://developers.google.com/identity/protocols/oauth2/native-app
//

import AuthenticationServices
import CryptoKit
import Foundation

enum GoogleOAuthError: Error, LocalizedError {
    case invalidClientID
    case consentFailed(String)
    case stateMismatch
    case providerError(String)
    case tokenExchangeFailed(String)
    case missingCallbackURL

    var errorDescription: String? {
        switch self {
        case .invalidClientID:
            return "That doesn't look like a Google OAuth client ID (expected format: 123-abc.apps.googleusercontent.com)."
        case .consentFailed(let message):
            return "Google sign-in failed: \(message)"
        case .stateMismatch:
            return "Google sign-in failed: unexpected response state."
        case .providerError(let message):
            return "Google returned an error: \(message)"
        case .tokenExchangeFailed(let message):
            return "Token exchange failed: \(message)"
        case .missingCallbackURL:
            return "Google sign-in failed: no callback URL received."
        }
    }
}

@MainActor
final class GoogleOAuthCoordinator {
    typealias ConsentRunner = @MainActor (URL, String) async throws -> URL

    static let youtubeScopes = "https://www.googleapis.com/auth/youtube.upload https://www.googleapis.com/auth/youtube.read-only"

    private static let authEndpoint = "https://accounts.google.com/o/oauth2/v2/auth"

    // MARK: Pure helpers

    /// `1234-abc.apps.googleusercontent.com` → `com.googleusercontent.apps.1234-abc`.
    /// Returns nil for anything that isn't a Google client ID.
    static func reverseClientIDScheme(clientID: String) -> String? {
        let trimmed = clientID.trimmingCharacters(in: .whitespacesAndNewlines)
        let suffix = ".apps.googleusercontent.com"
        guard trimmed.hasSuffix(suffix) else { return nil }
        let prefix = String(trimmed.dropLast(suffix.count))
        guard !prefix.isEmpty, !prefix.contains("/"), !prefix.contains(":") else { return nil }
        return "com.googleusercontent.apps.\(prefix)"
    }

    static func redirectURI(clientID: String) -> String? {
        guard let scheme = reverseClientIDScheme(clientID: clientID) else { return nil }
        return "\(scheme):/oauth2redirect"
    }

    static func base64URL(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    static func makeVerifier(randomBytes: [UInt8]) -> String {
        base64URL(Data(randomBytes))
    }

    static func codeChallenge(forVerifier verifier: String) -> String {
        base64URL(Data(SHA256.hash(data: Data(verifier.utf8))))
    }

    static func buildAuthURL(
        clientID: String,
        state: String,
        codeChallenge: String,
        redirectURI: String,
        scopes: String = youtubeScopes
    ) -> URL? {
        var components = URLComponents(string: authEndpoint)
        components?.queryItems = [
            URLQueryItem(name: "client_id", value: clientID),
            URLQueryItem(name: "redirect_uri", value: redirectURI),
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "scope", value: scopes),
            URLQueryItem(name: "state", value: state),
            URLQueryItem(name: "code_challenge", value: codeChallenge),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
            URLQueryItem(name: "access_type", value: "offline"),
            URLQueryItem(name: "prompt", value: "consent"),
        ]
        return components?.url
    }

    /// Extracts the authorization code, enforcing the CSRF `state` guard.
    static func parseCallback(_ url: URL, expectedState: String) throws -> String {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let queryItems = components.queryItems else {
            throw GoogleOAuthError.missingCallbackURL
        }
        let values = Dictionary(
            uniqueKeysWithValues: queryItems.compactMap { item in item.value.map { (item.name, $0) } })
        if let error = values["error"] {
            throw GoogleOAuthError.providerError(error)
        }
        guard values["state"] == expectedState else {
            throw GoogleOAuthError.stateMismatch
        }
        guard let code = values["code"], !code.isEmpty else {
            throw GoogleOAuthError.missingCallbackURL
        }
        return code
    }

    // MARK: Instance

    private let consentRunner: ConsentRunner
    private let session: URLSession
    private let randomBytes: () -> [UInt8]

    init(
        consentRunner: @escaping ConsentRunner = { url, scheme in
            try await GoogleOAuthCoordinator.defaultConsent(url: url, callbackScheme: scheme)
        },
        session: URLSession = .shared,
        randomBytes: @escaping () -> [UInt8] = { (0..<64).map { _ in UInt8.random(in: 0...255) } }
    ) {
        self.consentRunner = consentRunner
        self.session = session
        self.randomBytes = randomBytes
    }

    /// Runs the system-browser consent flow and returns the authorization code
    /// plus the PKCE verifier needed to exchange it.
    func runConsent(clientID: String) async throws -> (code: String, verifier: String) {
        guard let scheme = Self.reverseClientIDScheme(clientID: clientID),
              let redirect = Self.redirectURI(clientID: clientID) else {
            throw GoogleOAuthError.invalidClientID
        }
        let verifier = Self.makeVerifier(randomBytes: randomBytes())
        let state = Self.base64URL(Data(randomBytes()))
        guard let authURL = Self.buildAuthURL(
            clientID: clientID, state: state,
            codeChallenge: Self.codeChallenge(forVerifier: verifier), redirectURI: redirect) else {
            throw GoogleOAuthError.invalidClientID
        }
        let callback = try await consentRunner(authURL, scheme)
        let code = try Self.parseCallback(callback, expectedState: state)
        return (code, verifier)
    }

    // MARK: Default consent runner (system browser)

    @MainActor
    private static func defaultConsent(url: URL, callbackScheme: String) async throws -> URL {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<URL, Error>) in
            let authSession = ASWebAuthenticationSession(
                url: url, callbackURLScheme: callbackScheme
            ) { callbackURL, error in
                if let error {
                    continuation.resume(throwing: GoogleOAuthError.consentFailed(error.localizedDescription))
                } else if let callbackURL {
                    continuation.resume(returning: callbackURL)
                } else {
                    continuation.resume(throwing: GoogleOAuthError.missingCallbackURL)
                }
            }
            authSession.presentationContextProvider = KeyWindowPresentationContext()
            do {
                try authSession.start()
            } catch {
                continuation.resume(throwing: GoogleOAuthError.consentFailed(error.localizedDescription))
            }
        }
    }
}

/// Presents the auth session over the app's key window. The framework calls
/// `presentationAnchor` on the main thread, so `assumeIsolated` is safe here.
private final class KeyWindowPresentationContext: NSObject, ASWebAuthenticationPresentationContextProviding {
    nonisolated func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        MainActor.assumeIsolated {
            UIApplication.shared.connectedScenes
                .compactMap { $0 as? UIWindowScene }
                .flatMap(\.windows)
                .first(where: \.isKeyWindow)
                ?? ASPresentationAnchor()
        }
    }
}
```

Note: `import UIKit` is not needed — `UIApplication`/`UIWindowScene` come in via AuthenticationServices' UIKit dependency on iOS; if the build complains, add `import UIKit`.

- [ ] **Step 4: Run tests to verify they pass**

Run: the same `-only-testing:SocialMediaManagerTests/GoogleOAuthCoordinatorTests` command.
Expected: 12/12 PASS.

- [ ] **Step 5: Commit**

```bash
git add SocialMediaManager/Logic/GoogleOAuthCoordinator.swift SocialMediaManagerTests/GoogleOAuthCoordinatorTests.swift
git commit -m "Add Google OAuth coordinator with PKCE consent helpers

Co-Authored-By: Claude Code <noreply@anthropic.com>"
```

---

### Task 2: Token exchange, refresh, and connect

**Files:**
- Modify: `SocialMediaManager/Logic/GoogleOAuthCoordinator.swift` (add `GoogleTokenBundle`, `exchangeCode`, `refresh`, `connect`)
- Modify: `SocialMediaManagerTests/StubbedNetworkTests.swift` (add nested `GoogleOAuthTokenTests` suite inside `StubbedNetworkSuite`)

**Interfaces:**
- Consumes: Task 1's `GoogleOAuthCoordinator`, `GoogleOAuthError`, `redirectURI(clientID:)`, `runConsent(clientID:)`; test utilities `StubURLProtocol`, `stubSession()`, `URLRequest.capturedBody()` (in `SocialMediaManagerTests/Utilities/StubURLProtocol.swift`).
- Produces (Task 3 and Task 5 build on these):
  - `struct GoogleTokenBundle: Sendable, Equatable { var accessToken: String; var refreshToken: String; var expiresAt: Date }`
  - `static func exchangeCode(code: String, verifier: String, clientID: String, redirectURI: String, session: URLSession) async throws -> GoogleTokenBundle`
  - `static func refresh(clientID: String, refreshToken: String, session: URLSession) async throws -> GoogleTokenBundle`
  - `func connect(clientID: String) async throws -> GoogleTokenBundle` (instance; consent + exchange)

- [ ] **Step 1: Write the failing tests**

In `SocialMediaManagerTests/StubbedNetworkTests.swift`, inside `struct StubbedNetworkSuite` (after the `S3MediaHostTests` nested suite, still inside the outer suite's braces), add:

```swift
    // MARK: - GoogleOAuthCoordinator token endpoints

    @Suite struct GoogleOAuthTokenTests {
        private let clientID = "1234567890-abc123.apps.googleusercontent.com"
        private let redirect = "com.googleusercontent.apps.1234567890-abc123:/oauth2redirect"

        private func tokenResponse(status: Int, body: String) -> HTTPURLResponse {
            HTTPURLResponse(
                url: URL(string: "https://oauth2.googleapis.com/token")!, statusCode: status,
                httpVersion: "HTTP/1.1", headerFields: nil)!
        }

        @Test func exchangeCode_postsFormAndParsesBundle() async throws {
            StubURLProtocol.reset()
            StubURLProtocol.handler = { _ in
                let body = #"{"access_token":"yt-access","expires_in":3600,"refresh_token":"yt-refresh","token_type":"Bearer"}"#
                return (self.tokenResponse(status: 200, body: body), Data(body.utf8))
            }

            let bundle = try await GoogleOAuthCoordinator.exchangeCode(
                code: "code1", verifier: "verifier1", clientID: clientID,
                redirectURI: redirect, session: stubSession())

            #expect(bundle.accessToken == "yt-access")
            #expect(bundle.refreshToken == "yt-refresh")
            #expect(bundle.expiresAt > Date().addingTimeInterval(3500))

            let request = try #require(StubURLProtocol.lastRequest)
            #expect(request.httpMethod == "POST")
            let form = String(data: try #require(request.capturedBody()), encoding: .utf8) ?? ""
            #expect(form.contains("grant_type=authorization_code"))
            #expect(form.contains("code=code1"))
            #expect(form.contains("code_verifier=verifier1"))
            #expect(form.contains("client_id=1234567890-abc123.apps.googleusercontent.com"))
            // ":" and "/" in the redirect URI must be percent-encoded in a form body.
            #expect(form.contains("redirect_uri=com.googleusercontent.apps.1234567890-abc123%3A%2Foauth2redirect"))
        }

        @Test func exchangeCode_throwsOnErrorResponse() async throws {
            StubURLProtocol.reset()
            StubURLProtocol.handler = { _ in
                let body = #"{"error":"invalid_grant","error_description":"Bad Request"}"#
                return (self.tokenResponse(status: 400, body: body), Data(body.utf8))
            }
            await #expect(throws: GoogleOAuthError.self) {
                _ = try await GoogleOAuthCoordinator.exchangeCode(
                    code: "c", verifier: "v", clientID: self.clientID,
                    redirectURI: self.redirect, session: stubSession())
            }
        }

        @Test func refresh_sendsRefreshGrantAndKeepsOmittedToken() async throws {
            StubURLProtocol.reset()
            StubURLProtocol.handler = { _ in
                let body = #"{"access_token":"yt-new","expires_in":3600,"token_type":"Bearer"}"#
                return (self.tokenResponse(status: 200, body: body), Data(body.utf8))
            }

            let bundle = try await GoogleOAuthCoordinator.refresh(
                clientID: clientID, refreshToken: "old-refresh", session: stubSession())

            #expect(bundle.accessToken == "yt-new")
            // Google omits refresh_token on most refreshes; the old one stays valid.
            #expect(bundle.refreshToken == "old-refresh")

            let form = String(data: try #require(StubURLProtocol.lastRequest?.capturedBody()), encoding: .utf8) ?? ""
            #expect(form.contains("grant_type=refresh_token"))
            #expect(form.contains("refresh_token=old-refresh"))
            #expect(form.contains("client_id=1234567890-abc123.apps.googleusercontent.com"))
        }

        @Test func refresh_throwsOnRevokedToken() async throws {
            StubURLProtocol.reset()
            StubURLProtocol.handler = { _ in
                let body = #"{"error":"invalid_grant"}"#
                return (self.tokenResponse(status: 400, body: body), Data(body.utf8))
            }
            await #expect(throws: GoogleOAuthError.self) {
                _ = try await GoogleOAuthCoordinator.refresh(
                    clientID: self.clientID, refreshToken: "revoked", session: stubSession())
            }
        }
    }
```

- [ ] **Step 2: Run tests to verify they fail**

Run: `xcodebuild test -scheme SocialMediaManager -destination 'platform=iOS Simulator,id=58D35A7C-9456-4C9A-94D0-EF40EDA747BB' -only-testing:SocialMediaManagerTests/StubbedNetworkSuite/GoogleOAuthTokenTests 2>&1 | tail -20`
Expected: BUILD FAILURE — `cannot find 'GoogleTokenBundle' in scope` / `exchangeCode` not available.

- [ ] **Step 3: Write the implementation**

In `SocialMediaManager/Logic/GoogleOAuthCoordinator.swift`, add (inside the class for instance members, at file scope for the struct):

```swift
/// Tokens returned by Google's token endpoint for an installed app.
struct GoogleTokenBundle: Sendable, Equatable {
    var accessToken: String
    var refreshToken: String
    var expiresAt: Date
}
```

and inside `GoogleOAuthCoordinator`:

```swift
    // MARK: Token endpoint

    private static let tokenEndpoint = "https://oauth2.googleapis.com/token"

    /// Full connect flow: system-browser consent, then code-for-tokens exchange.
    func connect(clientID: String) async throws -> GoogleTokenBundle {
        let (code, verifier) = try await runConsent(clientID: clientID)
        guard let redirect = Self.redirectURI(clientID: clientID) else {
            throw GoogleOAuthError.invalidClientID
        }
        return try await Self.exchangeCode(
            code: code, verifier: verifier, clientID: clientID,
            redirectURI: redirect, session: session)
    }

    static func exchangeCode(
        code: String, verifier: String, clientID: String, redirectURI: String, session: URLSession
    ) async throws -> GoogleTokenBundle {
        let fields = [
            "client_id": clientID,
            "code": code,
            "code_verifier": verifier,
            "grant_type": "authorization_code",
            "redirect_uri": redirectURI,
        ]
        let bundle = try await postToken(fields: fields, session: session)
        return bundle
    }

    static func refresh(
        clientID: String, refreshToken: String, session: URLSession
    ) async throws -> GoogleTokenBundle {
        let fields = [
            "client_id": clientID,
            "refresh_token": refreshToken,
            "grant_type": "refresh_token",
        ]
        var bundle = try await postToken(fields: fields, session: session)
        if bundle.refreshToken.isEmpty {
            // Google omits refresh_token on most refreshes; the existing one stays valid.
            bundle.refreshToken = refreshToken
        }
        return bundle
    }

    private static func postToken(
        fields: [String: String], session: URLSession
    ) async throws -> GoogleTokenBundle {
        guard let url = URL(string: tokenEndpoint) else {
            throw GoogleOAuthError.tokenExchangeFailed("Invalid token endpoint URL")
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = formEncoded(fields)

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw GoogleOAuthError.tokenExchangeFailed("Unexpected response type")
        }
        guard (200...299).contains(http.statusCode) else {
            let message = String(data: data, encoding: .utf8) ?? "HTTP \(http.statusCode)"
            throw GoogleOAuthError.tokenExchangeFailed(message)
        }
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let accessToken = json["access_token"] as? String, !accessToken.isEmpty else {
            throw GoogleOAuthError.tokenExchangeFailed("Token response missing access_token")
        }
        let expiresIn = json["expires_in"] as? Int ?? 3600
        return GoogleTokenBundle(
            accessToken: accessToken,
            refreshToken: json["refresh_token"] as? String ?? "",
            expiresAt: Date().addingTimeInterval(TimeInterval(expiresIn))
        )
    }

    /// application/x-www-form-urlencoded encoding: percent-encode everything
    /// outside the RFC 3986 unreserved set (alphanumerics and -._~).
    private static func formEncoded(_ fields: [String: String]) -> Data {
        let allowed = CharacterSet(
            charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        let body = fields
            .map { key, value in
                "\(key)=\(value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value)"
            }
            .joined(separator: "&")
        return Data(body.utf8)
    }
```

(Also remove the now-unused `authEndpoint`-adjacent duplication if any; `exchangeCode`'s local `let bundle = ...; return bundle` may be simplified to a direct return.)

- [ ] **Step 4: Run tests to verify they pass**

Run: the same `-only-testing:SocialMediaManagerTests/StubbedNetworkSuite/GoogleOAuthTokenTests` command.
Expected: 4/4 PASS. Then run the whole serialized suite: `-only-testing:SocialMediaManagerTests/StubbedNetworkSuite` — expect 10/10 PASS (4 new token tests + the 6 pre-existing Instagram-publisher/S3-host tests).

- [ ] **Step 5: Commit**

```bash
git add SocialMediaManager/Logic/GoogleOAuthCoordinator.swift SocialMediaManagerTests/StubbedNetworkTests.swift
git commit -m "Add Google token exchange, refresh, and connect flow

Co-Authored-By: Claude Code <noreply@anthropic.com>"
```

---

### Task 3: YouTubePublisher rewrite

**Files:**
- Rewrite: `SocialMediaManager/Logic/Publishers/YouTubePublisher.swift`
- Create: `SocialMediaManagerTests/YouTubePublisherTests.swift`
- Modify: `SocialMediaManagerTests/StubbedNetworkTests.swift` (add nested `YouTubePublisherFlowTests`)
- Modify: `SocialMediaManagerTests/SupportedOptionsTests.swift`

**Interfaces:**
- Consumes: Task 2's `GoogleOAuthCoordinator.refresh(clientID:refreshToken:session:) -> GoogleTokenBundle`; `pollForCompletion(platform:itemId:post:credentials:policy:pollFn:)` and `RetryPolicy.asyncPolling` (existing, `Logic/Publishers/RetryPolicy.swift`); `PlatformCredential.accessToken/refreshToken/expiresAt/extra`; `SocialMediaPost.selection(for:)`; `SocialPlatform.youTube.publishCapabilities.defaultVisibility`; test utilities `StubURLProtocol`, `stubSession()`, `FakeMediaHost` not needed here.
- Produces (Tasks 4–5 build on these):
  - `YouTubePublisher.init(session: URLSession = .shared)`
  - `var supportedOptions: [PlatformOptionKind] { [.visibility] }`
  - `static func privacyStatus(for visibility: Visibility) -> String`
  - `static func videoTitle(title: String, content: String) -> String`
  - `static func uploadMetadata(title: String, description: String, privacyStatus: String) -> [String: Any]`
  - `static func clientID(from credentials: PlatformCredential) -> String?`
  - `static func hasTokens(_ credentials: PlatformCredential) -> Bool`
  - `static func needsRefresh(_ credentials: PlatformCredential, now: Date = .now) -> Bool`
  - `enum YouTubeError` cases: `notConfigured`, `invalidURL`, `networkError(Error)`, `apiError(statusCode: Int, message: String)`, `missingUploadSession`, `missingVideoId`, `authorizationExpired`, `imageNotSupported`, `textNotSupported`.

- [ ] **Step 1: Write the failing pure-helper and guard tests**

Create `SocialMediaManagerTests/YouTubePublisherTests.swift`:

```swift
//
//  YouTubePublisherTests.swift
//  SocialMediaManagerTests
//
//  Created by D on 2026-12-06.
//

import Foundation
import Testing
@testable import SocialMediaManager

@MainActor
struct YouTubePublisherTests {
    private func videoPost(title: String = "My Video", content: String = "desc") -> SocialMediaPost {
        SocialMediaPost(
            title: title, content: content,
            mediaItems: [MediaItem(data: Data("bytes".utf8), type: .video)],
            selectedPlatforms: [.youTube])
    }

    // MARK: Pure helpers

    @Test func privacyStatus_mapsVisibility() {
        #expect(YouTubePublisher.privacyStatus(for: .publicVisibility) == "public")
        #expect(YouTubePublisher.privacyStatus(for: .unlisted) == "unlisted")
        #expect(YouTubePublisher.privacyStatus(for: .privateVisibility) == "private")
        // `.friends` is not offered for YouTube; map it to the safe value.
        #expect(YouTubePublisher.privacyStatus(for: .friends) == "private")
    }

    @Test func videoTitle_prefersTitleThenContentFirstLine() {
        #expect(YouTubePublisher.videoTitle(title: "My Video", content: "desc") == "My Video")
        #expect(YouTubePublisher.videoTitle(title: "  ", content: "first line\nsecond") == "first line")
        #expect(YouTubePublisher.videoTitle(title: "", content: "") == "Untitled video")
    }

    @Test func videoTitle_truncatesTo100Characters() {
        let long = String(repeating: "a", count: 120)
        #expect(YouTubePublisher.videoTitle(title: long, content: "").count == 100)
    }

    @Test func uploadMetadata_shape() throws {
        let metadata = YouTubePublisher.uploadMetadata(
            title: "T", description: "D", privacyStatus: "unlisted")
        let data = try JSONSerialization.data(withJSONObject: metadata)
        let json = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let snippet = try #require(json["snippet"] as? [String: Any])
        let status = try #require(json["status"] as? [String: Any])
        #expect(snippet["title"] as? String == "T")
        #expect(snippet["description"] as? String == "D")
        #expect(status["privacyStatus"] as? String == "unlisted")
    }

    @Test func clientIDAndTokenGuards() {
        var credential = PlatformCredential(apiKey: "")
        #expect(YouTubePublisher.clientID(from: credential) == nil)
        #expect(YouTubePublisher.hasTokens(credential) == false)
        #expect(YouTubePublisher.needsRefresh(credential) == false)

        credential.extra = ["oauthClientId": " 1234567890-abc.apps.googleusercontent.com "]
        #expect(YouTubePublisher.clientID(from: credential) == "1234567890-abc.apps.googleusercontent.com")

        credential.accessToken = "yt-access"
        #expect(YouTubePublisher.hasTokens(credential) == true)

        // No refresh token: nothing to refresh with.
        #expect(YouTubePublisher.needsRefresh(credential) == false)

        credential.refreshToken = "yt-refresh"
        #expect(YouTubePublisher.needsRefresh(credential, now: Date()) == true, "expiresAt nil + refresh token => refresh")
        #expect(YouTubePublisher.needsRefresh(credential, now: Date().addingTimeInterval(-3600)) == false,
                "expiresAt far in the future => no refresh")
        #expect(YouTubePublisher.needsRefresh(credential, now: Date().addingTimeInterval(-3300)) == true,
                "expiry within 5 minutes => refresh")
    }

    // MARK: Guards (no network involved)

    @Test func publish_failsWhenNotConfigured() async throws {
        let publisher = YouTubePublisher()
        let result = try await publisher.publish(
            post: videoPost(), credentials: PlatformCredential(apiKey: "old-api-key"))
        #expect(result.status == .failed)
        #expect(result.error.lowercased().contains("connect"))
    }

    @Test func publish_failsForImageOnlyPost() async throws {
        let publisher = YouTubePublisher()
        let post = SocialMediaPost(
            title: "t", content: "c",
            mediaItems: [MediaItem(data: Data("img".utf8), type: .image)],
            selectedPlatforms: [.youTube])
        var credential = PlatformCredential(apiKey: "")
        credential.extra = ["oauthClientId": "1234567890-abc.apps.googleusercontent.com"]
        credential.accessToken = "yt-access"
        let result = try await publisher.publish(post: post, credentials: credential)
        #expect(result.status == .failed)
        #expect(result.error.lowercased().contains("image-only"))
    }

    @Test func publish_failsForTextOnlyPost() async throws {
        let publisher = YouTubePublisher()
        let post = SocialMediaPost(
            title: "t", content: "c", mediaItems: [], selectedPlatforms: [.youTube])
        var credential = PlatformCredential(apiKey: "")
        credential.extra = ["oauthClientId": "1234567890-abc.apps.googleusercontent.com"]
        credential.accessToken = "yt-access"
        let result = try await publisher.publish(post: post, credentials: credential)
        #expect(result.status == .failed)
        #expect(result.error.lowercased().contains("text-only"))
    }
}
```

- [ ] **Step 2: Run tests to verify they fail**

Run: `xcodebuild test -scheme SocialMediaManager -destination 'platform=iOS Simulator,id=58D35A7C-9456-4C9A-94D0-EF40EDA747BB' -only-testing:SocialMediaManagerTests/YouTubePublisherTests 2>&1 | tail -20`
Expected: BUILD FAILURE — `privacyStatus`/`videoTitle`/`uploadMetadata`/`clientID`/`hasTokens`/`needsRefresh` not found on `YouTubePublisher`.

- [ ] **Step 3: Write the failing network-flow tests**

In `SocialMediaManagerTests/StubbedNetworkTests.swift`, inside `StubbedNetworkSuite` (after `GoogleOAuthTokenTests`), add:

```swift
    // MARK: - YouTubePublisher network flows

    @MainActor
    @Suite struct YouTubePublisherFlowTests {
        private func youtubeCredential(
            accessToken: String = "yt-access",
            refreshToken: String = "yt-refresh",
            expiresIn: TimeInterval? = 3600
        ) -> PlatformCredential {
            var credential = PlatformCredential(apiKey: "")
            credential.extra = ["oauthClientId": "1234567890-abc123.apps.googleusercontent.com"]
            credential.accessToken = accessToken
            credential.refreshToken = refreshToken
            credential.expiresAt = expiresIn.map { Date().addingTimeInterval($0) }
            return credential
        }

        private func videoPost() -> SocialMediaPost {
            SocialMediaPost(
                title: "My Video", content: "desc",
                mediaItems: [MediaItem(data: Data("bytes".utf8), type: .video)],
                selectedPlatforms: [.youTube])
        }

        /// Standard stub handler. Declared `nonisolated` so the returned plain
        /// closure never carries actor isolation; each test precomputes it and,
        /// when wrapping it, calls the PRECOMPUTED closure from inside the
        /// handler (never an isolated method — the handler runs off the Main
        /// actor on URLSession's thread).
        nonisolated private func standardHandler(
            initStatus: Int = 200,
            tokenStatus: Int = 200,
            onInit: ((URLRequest) -> Void)? = nil
        ) -> (URLRequest) -> (HTTPURLResponse, Data) {
            { request in
                let url = request.url?.absoluteString ?? ""
                func respond(_ status: Int, _ body: String, headers: [String: String]? = nil) -> (HTTPURLResponse, Data) {
                    (HTTPURLResponse(
                        url: URL(string: url.isEmpty ? "https://x.example/" : url)!,
                        statusCode: status, httpVersion: "HTTP/1.1", headerFields: headers)!,
                     Data(body.utf8))
                }
                if url.contains("oauth2.googleapis.com/token") {
                    return respond(tokenStatus, #"{"access_token":"yt-new","expires_in":3600}"#)
                }
                if url.contains("uploadType=resumable") {
                    onInit?(request)
                    let headers = initStatus == 200 ? ["Location": "https://upload.example.com/session/1"] : nil
                    return respond(initStatus, #"{"error":{"message":"Invalid Credentials"}}"#, headers: headers)
                }
                if url.contains("upload.example.com/session/1") {
                    return respond(200, #"{"id":"vid123"}"#)
                }
                if url.contains("part=status") {
                    return respond(200, #"{"items":[{"status":{"processingStatus":"processed"}}]}"#)
                }
                return respond(404, "{}")
            }
        }

        @Test func publish_uploadsViaResumableSessionAndPollsToProcessed() async throws {
            StubURLProtocol.reset()
            StubURLProtocol.handler = standardHandler()
            let publisher = YouTubePublisher(session: stubSession())

            let result = try await publisher.publish(post: videoPost(), credentials: youtubeCredential())

            #expect(result.status == .published, "unexpected failure: \(result.error)")
            #expect(result.postURL == "https://www.youtube.com/watch?v=vid123")
        }

        @Test func publish_sendsSelectionVisibilityAsPrivacyStatus() async throws {
            StubURLProtocol.reset()
            let base = standardHandler()
            var capturedBody = Data()
            StubURLProtocol.handler = { request in
                if request.url?.absoluteString.contains("uploadType=resumable") == true,
                   request.httpMethod == "POST" {
                    capturedBody = request.capturedBody() ?? Data()
                }
                return base(request)
            }
            let publisher = YouTubePublisher(session: stubSession())
            let post = videoPost()
            post.setSelection(PlatformPublishSelection(format: nil, visibility: .unlisted), for: .youTube)

            let result = try await publisher.publish(post: post, credentials: youtubeCredential())

            #expect(result.status == .published, "unexpected failure: \(result.error)")
            let body = String(data: capturedBody, encoding: .utf8) ?? ""
            #expect(body.contains("\"privacyStatus\":\"unlisted\"") || body.contains("\"privacyStatus\": \"unlisted\""))
        }

        @Test func publish_refreshesProactivelyWhenTokenNearExpiry() async throws {
            StubURLProtocol.reset()
            let log = RequestLog()
            StubURLProtocol.handler = standardHandler(onInit: { log.requests.append($0) })
            let publisher = YouTubePublisher(session: stubSession())

            // Expires in 60s (< 5-minute window) => publisher refreshes before uploading.
            let result = try await publisher.publish(
                post: videoPost(), credentials: youtubeCredential(accessToken: "yt-stale", expiresIn: 60))

            #expect(result.status == .published, "unexpected failure: \(result.error)")
            let initRequest = try #require(log.requests.first)
            #expect(initRequest.value(forHTTPHeaderField: "Authorization") == "Bearer yt-new")
        }

        @Test func publish_refreshesAndRetriesOnceOnUnauthorized() async throws {
            StubURLProtocol.reset()
            StubURLProtocol.handler = standardHandler(initStatus: 401)
            let publisher = YouTubePublisher(session: stubSession())

            let result = try await publisher.publish(
                post: videoPost(), credentials: youtubeCredential(accessToken: "yt-stale"))

            #expect(result.status == .published, "unexpected failure: \(result.error)")
            #expect(result.postURL == "https://www.youtube.com/watch?v=vid123")
        }

        @Test func publish_failsWithReconnectMessageWhenRefreshFails() async throws {
            StubURLProtocol.reset()
            StubURLProtocol.handler = standardHandler(initStatus: 401, tokenStatus: 400)
            let publisher = YouTubePublisher(session: stubSession())

            let result = try await publisher.publish(post: videoPost(), credentials: youtubeCredential())

            #expect(result.status == .failed)
            #expect(result.error.lowercased().contains("reconnect"))
        }

        @Test func publish_failsWithReconnectMessageWithoutRefreshToken() async throws {
            StubURLProtocol.reset()
            StubURLProtocol.handler = standardHandler(initStatus: 401)
            let publisher = YouTubePublisher(session: stubSession())

            let result = try await publisher.publish(
                post: videoPost(), credentials: youtubeCredential(refreshToken: ""))

            #expect(result.status == .failed)
            #expect(result.error.lowercased().contains("reconnect"))
        }

        @Test func publish_failsWhenUploadSessionMissing() async throws {
            StubURLProtocol.reset()
            StubURLProtocol.handler = { _ in
                // 200 without a Location header.
                (HTTPURLResponse(
                    url: URL(string: "https://www.googleapis.com/upload/youtube/v3/videos")!,
                    statusCode: 200, httpVersion: "HTTP/1.1", headerFields: nil)!, Data())
            }
            let publisher = YouTubePublisher(session: stubSession())

            let result = try await publisher.publish(post: videoPost(), credentials: youtubeCredential())

            #expect(result.status == .failed)
            #expect(result.error.lowercased().contains("session"))
        }
    }

    /// Records requests observed by a stub handler (reference type so the
    /// handler closure can append from URLSession's thread). Declared at
    /// `StubbedNetworkSuite` scope, after the nested suites.
    private final class RequestLog: @unchecked Sendable {
        var requests: [URLRequest] = []
    }
```

- [ ] **Step 4: Run the flow tests to verify they fail**

Run: `xcodebuild test -scheme SocialMediaManager -destination 'platform=iOS Simulator,id=58D35A7C-9456-4C9A-94D0-EF40EDA747BB' -only-testing:SocialMediaManagerTests/StubbedNetworkSuite/YouTubePublisherFlowTests 2>&1 | tail -20`
Expected: still BUILD FAILURE (same missing symbols as Step 2) or, if the old publisher still compiles, test failures — the old `YouTubePublisher` has no `init(session:)`.

- [ ] **Step 5: Rewrite the publisher**

Replace the entire contents of `SocialMediaManager/Logic/Publishers/YouTubePublisher.swift` with:

```swift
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
            }
        }
    }

    private let logger = Logger(subsystem: "com.socialmediamanager.youtube", category: "Publisher")
    private let session: URLSession

    init(session: URLSession = .shared) {
        self.session = session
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
        [
            "snippet": ["title": title, "description": description],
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
        guard let videoItem = post.mediaItems.first(where: { $0.type == .video }), !videoItem.data.isEmpty else {
            let error: YouTubeError = post.mediaItems.contains(where: { $0.type == .image })
                ? .imageNotSupported : .textNotSupported
            return failedResult(post: post, error: error)
        }

        do {
            var credential = credentials
            if Self.needsRefresh(credentials) {
                credential = try await performRefresh(credentials, clientID: clientID)
            }
            let outcome = try await uploadWithOneRetry(
                post: post, data: videoItem.data, credential: credential, clientID: clientID)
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
        post: SocialMediaPost, data: Data, credential: PlatformCredential, clientID: String
    ) async throws -> UploadOutcome {
        do {
            return try await uploadOnce(post: post, data: data, credential: credential)
        } catch YouTubeError.apiError(401, _) {
            guard !credential.refreshToken.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw YouTubeError.authorizationExpired
            }
            let refreshed = try await performRefresh(credential, clientID: clientID)
            return try await uploadOnce(post: post, data: data, credential: refreshed)
        }
    }

    private func uploadOnce(
        post: SocialMediaPost, data: Data, credential: PlatformCredential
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
        initRequest.setValue("\(data.count)", forHTTPHeaderField: "X-Upload-Content-Length")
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

        // Step 2: PUT the video bytes.
        var putRequest = URLRequest(url: uploadURL)
        putRequest.httpMethod = "PUT"
        putRequest.setValue("video/mp4", forHTTPHeaderField: "Content-Type")
        putRequest.httpBody = data

        let (putData, putResponse) = try await session.data(for: putRequest)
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

        logger.info("Video uploaded with ID: \(videoID, privacy: .public)")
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
```

If `PublicationResult`'s memberwise init does not accept `publishedAt:`/`attempts:` alongside `error:`, match the existing call shape used by `pollForCompletion` in `Logic/Publishers/RetryPolicy.swift` (it constructs `PublicationResult(platform:post:status:postURL:error:publishedAt:attempts:)`).

- [ ] **Step 6: Run pure + flow tests to verify they pass**

Run both:
`-only-testing:SocialMediaManagerTests/YouTubePublisherTests` and `-only-testing:SocialMediaManagerTests/StubbedNetworkSuite/YouTubePublisherFlowTests`
Expected: 8/8 pure + 7/7 flow PASS.

- [ ] **Step 7: Update SupportedOptionsTests**

In `SocialMediaManagerTests/SupportedOptionsTests.swift`, replace:

```swift
        #expect(publisher.supportedOptions(for: .youTube).isEmpty)
```

with:

```swift
        // YouTube declares a visibility option since the OAuth rework (increment 4).
        #expect(publisher.supportedOptions(for: .youTube) == [.visibility])
```

- [ ] **Step 8: Run the full unit-test surface for regressions**

Run: `xcodebuild test -scheme SocialMediaManager -destination 'platform=iOS Simulator,id=58D35A7C-9456-4C9A-94D0-EF40EDA747BB' -only-testing:SocialMediaManagerTests 2>&1 | grep -E "Test case .*failed|TEST" | head`
Expected: `** TEST SUCCEEDED **`, no failed cases. (UI tests are excluded by `-only-testing:SocialMediaManagerTests`.)

- [ ] **Step 9: Commit**

```bash
git add SocialMediaManager/Logic/Publishers/YouTubePublisher.swift SocialMediaManagerTests/YouTubePublisherTests.swift SocialMediaManagerTests/StubbedNetworkTests.swift SocialMediaManagerTests/SupportedOptionsTests.swift
git commit -m "Rewrite YouTubePublisher for OAuth resumable uploads with visibility

Co-Authored-By: Claude Code <noreply@anthropic.com>"
```

---

### Task 4: Platform availability wiring

**Files:**
- Modify: `SocialMediaManager/Models/SocialPlatform.swift:58` (`requiredCredentials` for `.youTube`)
- Modify: `SocialMediaManagerTests/SocialPlatformConfigurationTests.swift` (fixtures + one new test)

**Interfaces:**
- Consumes: Task 3's credential contract (`extra["oauthClientId"]` + `accessToken`).
- Produces: `SocialPlatform.youTube.requiredCredentials == [.extra("oauthClientId"), .accessToken]`, which drives `isConfigured`/`configuredPlatforms` (compose availability) and `PostEntryViewModel.availablePlatforms`.

- [ ] **Step 1: Update the test fixtures and add the connection test (RED)**

In `SocialMediaManagerTests/SocialPlatformConfigurationTests.swift`:

1. In `requiredFieldsByPlatform`, change the `.youTube` entry from `["apiKey"]` to:

```swift
    .youTube: ["oauthClientId", "accessToken"],
```

2. In `fullCredential(for:)`, change the `.youTube` case to:

```swift
    case .youTube:
        var credential = PlatformCredential(apiKey: "")
        credential.accessToken = "yt-access-token"
        credential.extra = ["oauthClientId": "1234567890-abc123.apps.googleusercontent.com"]
        return credential
```

(The `clearing(field:)` helper's default branch already blanks `extra` fields, and the whitespace test blanks `accessToken`, so both existing parameterized tests keep working unchanged.)

3. Add this test inside `struct SocialPlatformConfigurationTests`:

```swift
    @Test
    func isConfigured_isFalse_forYouTube_clientIDWithoutConnection() {
        var credential = PlatformCredential(apiKey: "")
        credential.extra = ["oauthClientId": "1234567890-abc123.apps.googleusercontent.com"]
        #expect(SocialPlatform.youTube.isConfigured(with: credential) == false,
                "A client ID alone shouldn't make YouTube available; the account must be connected")
        credential.accessToken = "yt-access-token"
        #expect(SocialPlatform.youTube.isConfigured(with: credential) == true)
    }
```

- [ ] **Step 2: Run tests to verify they fail**

Run: `xcodebuild test -scheme SocialMediaManager -destination 'platform=iOS Simulator,id=58D35A7C-9456-4C9A-94D0-EF40EDA747BB' -only-testing:SocialMediaManagerTests/SocialPlatformConfigurationTests 2>&1 | tail -20`
Expected: FAIL — `isConfigured_isTrue_whenAllRequiredFieldsAreSet(youTube)` (production still requires `apiKey`, fixture no longer sets it) and `isConfigured_isFalse_whenAnyRequiredFieldIsMissing(youTube)`.

- [ ] **Step 3: Change production `requiredCredentials`**

In `SocialMediaManager/Models/SocialPlatform.swift`, change:

```swift
        case .youTube: return [.apiKey]
```

to:

```swift
        case .youTube: return [.extra("oauthClientId"), .accessToken]
```

- [ ] **Step 4: Run tests to verify they pass**

Run: the same `-only-testing:SocialMediaManagerTests/SocialPlatformConfigurationTests` command.
Expected: all PASS (including the new connection test).

- [ ] **Step 5: Commit**

```bash
git add SocialMediaManager/Models/SocialPlatform.swift SocialMediaManagerTests/SocialPlatformConfigurationTests.swift
git commit -m "Require connected OAuth credential for YouTube availability

Co-Authored-By: Claude Code <noreply@anthropic.com>"
```

---

### Task 5: Settings UI — Client ID field, Connect button, status

**Files:**
- Modify: `SocialMediaManager/Logic/AppStrings.swift` (inside `public struct Settings`)
- Modify: `SocialMediaManager/CustomViews/SettingsView.swift`
- Modify: `SocialMediaManagerUITests/PlatformSetupUITests.swift`

**Interfaces:**
- Consumes: Task 2's `GoogleOAuthCoordinator().connect(clientID:) -> GoogleTokenBundle` and `reverseClientIDScheme(clientID:)`; Task 1's `GoogleOAuthError` messages; existing `extraFieldBinding(for:key:)`, `saveCredentials()`, `sectionHeader(title:for:)`.
- Produces: Settings YouTube section with `AppStrings.Settings.youtubeClientId` field (key `oauthClientId`), Connect/Reconnect button, connected caption; `isConnecting`/`youtubeIssueMessage` state.

- [ ] **Step 1: Write the failing UI test**

In `SocialMediaManagerUITests/PlatformSetupUITests.swift`, add inside the class:

```swift
    @MainActor
    func testSettingsShowsYouTubeOAuthControls() throws {
        let app = XCUIApplication()
        app.launch()

        app.buttons["Settings"].tap()

        // YouTube is the first Settings section, so its fields are visible at launch.
        let clientIdField = app.textFields["Google OAuth Client ID"]
        XCTAssertTrue(clientIdField.waitForExistence(timeout: 5), "Client ID field missing")
        let connectButton = app.buttons["Connect Google Account"]
        let reconnectButton = app.buttons["Reconnect"]
        XCTAssertTrue(connectButton.exists || reconnectButton.exists,
                      "Expected Connect Google Account (or Reconnect when already connected)")
    }
```

- [ ] **Step 2: Run the UI test to verify it fails**

Run: `xcodebuild test -scheme SocialMediaManager -destination 'platform=iOS Simulator,id=58D35A7C-9456-4C9A-94D0-EF40EDA747BB' -only-testing:SocialMediaManagerUITests/PlatformSetupUITests/testSettingsShowsYouTubeOAuthControls 2>&1 | tail -20`
Expected: FAIL — no text field labeled "Google OAuth Client ID" (the section still shows "API Key").

- [ ] **Step 3: Add AppStrings**

In `SocialMediaManager/Logic/AppStrings.swift`, inside `public struct Settings` (after `s3PublicBase`), add:

```swift
        public static let youtubeClientId = String(localized: "Google OAuth Client ID")
        public static let youtubeConnectButton = String(localized: "Connect Google Account")
        public static let youtubeReconnectButton = String(localized: "Reconnect")
        public static let youtubeConnected = String(localized: "Connected")
        public static let youtubeNotConnected = String(localized: "Not connected")
        public static let youtubeClientIdMissing = String(localized: "Enter your Google OAuth Client ID first.")
        public static let googleSignInTitle = String(localized: "Google Sign-In")
```

- [ ] **Step 4: Rewire the SettingsView YouTube section**

In `SocialMediaManager/CustomViews/SettingsView.swift`:

1. Add state next to `hostingIssueMessage`:

```swift
     @State private var isConnecting = false
     @State private var youtubeIssueMessage: String?
```

2. Replace the `.youTube` case in `platformCredentialSection(for:)`:

```swift
        case .youTube:
            Section {
                TextField(AppStrings.Settings.youtubeClientId, text: extraFieldBinding(for: platform, key: "oauthClientId"))
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                HStack {
                    Text(isYouTubeConnected ? AppStrings.Settings.youtubeConnected : AppStrings.Settings.youtubeNotConnected)
                        .font(.caption)
                        .foregroundStyle(isYouTubeConnected ? Color.green : Color.secondary)
                    Spacer()
                    if isConnecting {
                        ProgressView()
                    } else {
                        Button(isYouTubeConnected ? AppStrings.Settings.youtubeReconnectButton : AppStrings.Settings.youtubeConnectButton) {
                            Task { await connectYouTube() }
                        }
                        .disabled(isConnecting)
                    }
                }
            } header: {
                sectionHeader(title: "YouTube", for: platform)
            }
```

3. Add the connect logic and computed property (near `handleSave`). Note the `@MainActor`
   annotation — `connectYouTube` calls the MainActor-isolated coordinator:

```swift
    private var isYouTubeConnected: Bool {
        let credential = credentials[.youTube] ?? PlatformCredential(apiKey: "")
        return !credential.accessToken.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || !credential.refreshToken.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    @MainActor
    private func connectYouTube() async {
        isConnecting = true
        defer { isConnecting = false }
        let clientID = (credentials[.youTube]?.extra?["oauthClientId"] ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clientID.isEmpty else {
            youtubeIssueMessage = AppStrings.Settings.youtubeClientIdMissing
            return
        }
        guard GoogleOAuthCoordinator.reverseClientIDScheme(clientID: clientID) != nil else {
            youtubeIssueMessage = AppStrings.Settings.youtubeClientIdInvalid
            return
        }
        do {
            let bundle = try await GoogleOAuthCoordinator().connect(clientID: clientID)
            var credential = credentials[.youTube] ?? PlatformCredential(apiKey: "")
            credential.accessToken = bundle.accessToken
            credential.refreshToken = bundle.refreshToken
            credential.expiresAt = bundle.expiresAt
            credentials[.youTube] = credential
            saveCredentials()
        } catch {
            youtubeIssueMessage = error.localizedDescription
        }
    }
```

This references `AppStrings.Settings.youtubeClientIdInvalid` — add it to the AppStrings block from Step 3:

```swift
        public static let youtubeClientIdInvalid = String(localized: "That doesn't look like a Google OAuth client ID (expected format: 123-abc.apps.googleusercontent.com).")
```

4. Add a second alert next to the existing hosting-issue alert:

```swift
                  .alert(
                    AppStrings.Settings.googleSignInTitle,
                    isPresented: Binding(
                        get: { youtubeIssueMessage != nil },
                        set: { if !$0 { youtubeIssueMessage = nil } }
                    ),
                    presenting: youtubeIssueMessage
                  ) { _ in
                    Button(AppStrings.Settings.cancelButton, role: .cancel) { }
                  } message: { message in
                    Text(message)
                  }
```

- [ ] **Step 5: Run the UI test to verify it passes**

Run: the same `-only-testing:...PlatformSetupUITests/testSettingsShowsYouTubeOAuthControls` command.
Expected: PASS.

- [ ] **Step 6: Run the whole UI test class for regressions**

Run: `xcodebuild test -scheme SocialMediaManager -destination 'platform=iOS Simulator,id=58D35A7C-9456-4C9A-94D0-EF40EDA747BB' -only-testing:SocialMediaManagerUITests/PlatformSetupUITests 2>&1 | grep -E "Test case .*failed|TEST" | head`
Expected: `** TEST SUCCEEDED **`. If `testSettingsHelpButtonOpensSetupInstructions` now fails because the YouTube section layout shifted, do NOT chase it — Task 6 rewrites the help intro anyway; but the help test asserts YouTube's *intro string*, which Task 6 changes, so a failure there is expected ONLY if Task 6 already landed. At this point in the order it must still pass; if it fails for another reason (virtualization), apply the existing `scrollUntil` pattern.

- [ ] **Step 7: Commit**

```bash
git add SocialMediaManager/Logic/AppStrings.swift SocialMediaManager/CustomViews/SettingsView.swift SocialMediaManagerUITests/PlatformSetupUITests.swift
git commit -m "Add YouTube OAuth connect flow to Settings

Co-Authored-By: Claude Code <noreply@anthropic.com>"
```

---

### Task 6: Docs — in-app help and Configuration.md

**Files:**
- Modify: `SocialMediaManager/Logic/PlatformHelpContent.swift` (the `youTube` content block)
- Modify: `SocialMediaManagerUITests/PlatformSetupUITests.swift` (help-test intro string)
- Modify: `Configuration.md` (section 1 + YouTube credentials table)

**Interfaces:**
- Consumes: Task 5's Settings field labels (help text must name them exactly: "OAuth Client ID" field is labeled "Google OAuth Client ID"; button "Connect Google Account").
- Produces: updated help content + docs; the help UI test's expected intro string.

- [ ] **Step 1: Rewrite the YouTube help content**

In `SocialMediaManager/Logic/PlatformHelpContent.swift`, replace the entire `static let youTube = PlatformHelpContent(...)` block with:

```swift
    static let youTube = PlatformHelpContent(
        title: String(localized: "YouTube"),
        introduction: String(localized: "YouTube uploads require OAuth 2.0. Create an OAuth client in the Google Cloud Console, paste its ID below, and connect your Google account."),
        steps: [
            String(localized: "Open the Google Cloud Console and sign in with your Google account."),
            String(localized: "Create a project (or select an existing one), then go to APIs & Services → Library, search for YouTube Data API v3, and click Enable."),
            String(localized: "Configure the OAuth consent screen: choose External, and add the Google account you will publish with as a test user."),
            String(localized: "Go to APIs & Services → Credentials, click Create Credentials → OAuth client ID, choose application type iOS, and enter the bundle ID com.azona.productivity.SocialMediaManager."),
            String(localized: "Copy the generated client ID (it ends in .apps.googleusercontent.com) into the Google OAuth Client ID field."),
            String(localized: "Tap Connect Google Account and sign in with the Google account that owns your videos."),
        ],
        note: String(localized: "Until the consent screen passes Google's verification, only added test users can connect. Tokens are stored in the Keychain and refresh automatically; reconnect any time from here."),
        portalURL: URL(string: "https://console.cloud.google.com")!,
        portalLinkLabel: String(localized: "Open Google Cloud Console")
    )
```

- [ ] **Step 2: Update the help UI test's expected intro**

In `SocialMediaManagerUITests/PlatformSetupUITests.swift`, in `testSettingsHelpButtonOpensSetupInstructions`, replace:

```swift
        let intro = app.staticTexts["Create an API key in the Google Cloud Console with the YouTube Data API enabled."]
```

with:

```swift
        let intro = app.staticTexts["YouTube uploads require OAuth 2.0. Create an OAuth client in the Google Cloud Console, paste its ID below, and connect your Google account."]
```

- [ ] **Step 3: Rewrite Configuration.md section 1**

Replace the whole of `## 1. YouTube (Google Cloud Console)` — from its heading through the `> **Note:**` paragraph about OAuth 2.0 for uploads — with:

```markdown
## 1. YouTube (Google Cloud Console — OAuth 2.0)

Publishing videos to YouTube requires an **OAuth 2.0 client**. The app runs the consent flow in the
system browser and stores the tokens in the Keychain; there is no API-key path for uploads.

1.  **Go to Google Cloud Console**: [console.cloud.google.com](https://console.cloud.google.com)
2.  **Create or select a project**:
    *   Click the project dropdown at the top.
    *   Select **New Project** (or an existing one), e.g. "SocialMediaManager".
3.  **Enable YouTube Data API v3**:
    *   Go to **APIs & Services > Library**.
    *   Search for "YouTube Data API v3" and click **Enable**.
4.  **Configure the OAuth consent screen**:
    *   Choose **External** and fill in the required app name and contact email.
    *   Add the Google account(s) you will publish with as **test users**.
5.  **Create an OAuth client ID**:
    *   Go to **APIs & Services > Credentials** → **Create Credentials > OAuth client ID**.
    *   Application type: **iOS**; Bundle ID: `com.azona.productivity.SocialMediaManager`.
    *   Copy the generated **client ID** (it ends in `.apps.googleusercontent.com`).
6.  **In the app**: paste the client ID into YouTube → **Google OAuth Client ID**, then tap
    **Connect Google Account** and sign in.

> **Note:** Until the consent screen passes Google's verification, only accounts added as test
> users can connect, and uploads stay in testing mode. Access tokens refresh automatically;
> revoke access anytime at [myaccount.google.com/permissions](https://myaccount.google.com/permissions).
```

- [ ] **Step 4: Update the YouTube credentials table**

In `Configuration.md`, replace the `### YouTube` table and notes with:

```markdown
### YouTube

| Field | Keychain Key | Source | Purpose |
|-------|-------------|--------|---------|
| `extra.oauthClientId` | `apiKey_YouTube` | Google Cloud Console → Credentials → OAuth client ID (iOS type) | Identifies the app in Google's OAuth flow |
| `accessToken` | `apiKey_YouTube` | App's Connect flow (system browser) | Bearer token for upload/status APIs (~1 h; refreshed automatically) |
| `refreshToken` | `apiKey_YouTube` | App's Connect flow | Silently obtains new access tokens (valid until revoked) |

- **Key type:** Generic Password
- **Storage:** `apiKey_YouTube` in the iOS Keychain
- **Note:** YouTube appears in the post composer only when the client ID is set AND the account
  is connected (see section 1). The old API-key field was removed — API keys cannot authorize
  uploads.
```

- [ ] **Step 5: Run the help UI test**

Run: `xcodebuild test -scheme SocialMediaManager -destination 'platform=iOS Simulator,id=58D35A7C-9456-4C9A-94D0-EF40EDA747BB' -only-testing:SocialMediaManagerUITests/PlatformSetupUITests/testSettingsHelpButtonOpensSetupInstructions 2>&1 | tail -10`
Expected: PASS with the new intro string.

- [ ] **Step 6: Commit**

```bash
git add SocialMediaManager/Logic/PlatformHelpContent.swift SocialMediaManagerUITests/PlatformSetupUITests.swift Configuration.md
git commit -m "Document YouTube OAuth setup in help and Configuration.md

Co-Authored-By: Claude Code <noreply@anthropic.com>"
```

---

### Task 7: Full verification, push, and PR

**Files:**
- None (verification + integration only).

**Interfaces:**
- Consumes: everything from Tasks 1–6.
- Produces: a green full-suite run, a pushed branch, and PR #_ against `main`.

- [ ] **Step 1: Full suite**

Run:

```bash
mkdir -p /Users/df/git/SocialMediaManager/.superpowers/sdd/2026-12-06-youtube-oauth-rework
xcodebuild test -scheme SocialMediaManager -destination 'platform=iOS Simulator,id=58D35A7C-9456-4C9A-94D0-EF40EDA747BB' > /Users/df/git/SocialMediaManager/.superpowers/sdd/2026-12-06-youtube-oauth-rework/full-suite.log 2>&1
grep -cE "Test case .*passed" /Users/df/git/SocialMediaManager/.superpowers/sdd/2026-12-06-youtube-oauth-rework/full-suite.log
grep -E "Test case .*failed|TEST FAILED|TEST SUCCEEDED" /Users/df/git/SocialMediaManager/.superpowers/sdd/2026-12-06-youtube-oauth-rework/full-suite.log | head
```

(If the run exceeds the foreground timeout, move it to a background task and read the log file.)
Expected: `** TEST SUCCEEDED **`, 0 failed test cases. Investigate ANY failure before proceeding — do not attribute it to flakiness without a rerun.

- [ ] **Step 2: Record verify-at-implementation marker status**

The five spec open items (scope sufficiency, reverse-client-ID redirect acceptance, offline
refresh-token reliability, `video/mp4` for `.mov`, unverified-app restrictions) require a real
Google account / manual device run. Do NOT fake-verify them. List them in the PR body under
"Manual verification pending" so the reviewer knows exactly what remains.

- [ ] **Step 3: Push and open the PR**

```bash
git push -u origin feature/youtube-oauth-rework
gh pr create --base main --head feature/youtube-oauth-rework \
  --title "YouTube OAuth rework: system-browser PKCE uploads + visibility (increment 4)" \
  --body "$(cat <<'EOF'
## What

Replaces the API-key-only YouTube publisher (which could never authenticate an upload — an API key is not an OAuth token) with a working OAuth 2.0 flow, and activates YouTube's visibility picker (increment 4).

- **GoogleOAuthCoordinator** — hand-rolled OAuth 2.0 for installed apps: PKCE (S256, verified against the RFC 7636 test vector), system-browser consent via ASWebAuthenticationSession with a runtime-derived reverse-client-ID redirect (no Info.plist changes), code exchange, and silent refresh. No external dependencies.
- **YouTubePublisher rewrite** — resumable upload (session init + PUT), proactive refresh within 5 minutes of expiry, one refresh-and-retry on 401, processing-status polling (the old code polled for public/unlisted while hardcoding private — it could never complete), user-chosen privacyStatus (public/unlisted/private), title fallback + 100-char truncation.
- **Settings** — YouTube section: OAuth Client ID field, Connect/Reconnect button, connected status; the dead API Key field is removed. YouTube appears in the composer only when configured AND connected.
- **Docs** — in-app help and Configuration.md rewritten for the OAuth client setup.

## Testing

Full suite: <N> passed, 0 failed (xcodebuild test, iOS 26.5 simulator). New coverage: PKCE/redirect/auth-URL/callback pure helpers, token exchange + refresh (stubbed), publisher happy path/visibility/refresh/retry/error mapping (stubbed), availability fixtures, Settings UI presence.

## Manual verification pending (needs a real Google account)

1. Whether `youtube.upload` alone suffices for status polling (drop `youtube.read-only` if confirmed).
2. iOS-type client accepting the runtime-derived reverse-client-ID redirect.
3. `access_type=offline` + `prompt=consent` reliably returning a refresh token.
4. `Content-Type: video/mp4` accepted for `.mov` sources.
5. Unverified-app restrictions: only test users can connect until the consent screen passes verification.

Spec: `docs/superpowers/specs/2026-12-06-youtube-oauth-rework-design.md`
Plan: `docs/superpowers/plans/2026-12-06-youtube-oauth-rework.md`

🤖 Generated with [Claude Code](https://claude.com/claude-code)
EOF
)"
```

Replace `<N>` with the passing-test count from Step 1.

- [ ] **Step 4: Report the PR URL to the human partner and stop.**

Do not merge — integration is their decision.
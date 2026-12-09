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
                .compactMap { item in item.value.map { (item.name, $0) } })
        #expect(query["client_id"] == clientID)
        #expect(query["response_type"] == "code")
        #expect(query["code_challenge"] == "ch9")
        #expect(query["code_challenge_method"] == "S256")
        #expect(query["access_type"] == "offline")
        #expect(query["prompt"] == "consent")
        #expect(query["state"] == "st4te")
        #expect(query["scope"] == GoogleOAuthCoordinator.youtubeScopes)
    }

    /// Google's scope directory and the v3 discovery document spell the read-only
    /// scope "youtube.readonly" (NO hyphen) — the hyphenated "youtube.read-only"
    /// does not exist for YouTube (hyphenated .read-only is other Google APIs'
    /// style, e.g. container.read-only). The discovery document also settles
    /// videos.list (status polling): it accepts youtube.readonly, NOT youtube.upload,
    /// so both scopes are required. Verified 2026-12-08 against
    /// developers.google.com/identity/protocols/oauth2/scopes and
    /// googleapis.com/discovery/v1/apis/youtube/v3/rest.
    @Test func youtubeScopes_useCanonicalGoogleSpelling() {
        #expect(GoogleOAuthCoordinator.youtubeScopes.contains("https://www.googleapis.com/auth/youtube.upload"))
        #expect(GoogleOAuthCoordinator.youtubeScopes.contains("https://www.googleapis.com/auth/youtube.readonly"))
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

    @Test func parseCallback_prefersFirstValueWhenKeysAreDuplicated() throws {
        // A callback with a repeated query parameter must not trap (a
        // duplicate-key `Dictionary(uniqueKeysWithValues:)` crashes); the
        // first occurrence wins.
        let callback = URL(string: "com.googleusercontent.apps.1234567890-abc123:/oauth2redirect?code=a&code=b&state=st4te")!
        #expect(try GoogleOAuthCoordinator.parseCallback(callback, expectedState: "st4te") == "a")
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
        let capturedURL = try #require(capture.url)
        #expect(capturedURL.host == "accounts.google.com")
        #expect(capturedURL.path == "/o/oauth2/v2/auth")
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

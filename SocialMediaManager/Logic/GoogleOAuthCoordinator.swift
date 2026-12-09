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
#if os(macOS)
import AppKit
#endif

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

/// Tokens returned by Google's token endpoint for an installed app.
struct GoogleTokenBundle: Sendable, Equatable {
    var accessToken: String
    var refreshToken: String
    var expiresAt: Date
}

/// File-scope rather than a `static` member so the `nonisolated` token helpers
/// below can reach it without MainActor isolation.
private let googleTokenEndpoint = "https://oauth2.googleapis.com/token"

@MainActor
final class GoogleOAuthCoordinator {
    typealias ConsentRunner = @MainActor (URL, String) async throws -> URL

    // Canonical Google spellings (scope directory + v3 discovery doc, verified 2026-12-08):
    // "youtube.readonly" has NO hyphen; videos.list (status polling) requires it —
    // youtube.upload alone is not accepted for reads.
    static let youtubeScopes = "https://www.googleapis.com/auth/youtube.upload https://www.googleapis.com/auth/youtube.readonly"

    private static let authEndpoint = "https://accounts.google.com/o/oauth2/v2/auth"

    /// `ASWebAuthenticationSession.presentationContextProvider` is weak, so the
    /// provider needs a strong reference that outlives `start()`. The context is
    /// stateless, so a process-lifetime static is safe.
    private static let sharedPresentationContext = KeyWindowPresentationContext()

    // MARK: Pure helpers

    /// `1234-abc.apps.googleusercontent.com` → `com.googleusercontent.apps.1234-abc`.
    /// Returns nil for anything that isn't a Google client ID.
    nonisolated static func reverseClientIDScheme(clientID: String) -> String? {
        let trimmed = clientID.trimmingCharacters(in: .whitespacesAndNewlines)
        let suffix = ".apps.googleusercontent.com"
        guard trimmed.hasSuffix(suffix) else { return nil }
        let prefix = String(trimmed.dropLast(suffix.count))
        guard !prefix.isEmpty, !prefix.contains("/"), !prefix.contains(":") else { return nil }
        return "com.googleusercontent.apps.\(prefix)"
    }

    nonisolated static func redirectURI(clientID: String) -> String? {
        guard let scheme = reverseClientIDScheme(clientID: clientID) else { return nil }
        return "\(scheme):/oauth2redirect"
    }

    nonisolated static func base64URL(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    nonisolated static func makeVerifier(randomBytes: [UInt8]) -> String {
        base64URL(Data(randomBytes))
    }

    nonisolated static func codeChallenge(forVerifier verifier: String) -> String {
        base64URL(Data(SHA256.hash(data: Data(verifier.utf8))))
    }

    nonisolated static func buildAuthURL(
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
    nonisolated static func parseCallback(_ url: URL, expectedState: String) throws -> String {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let queryItems = components.queryItems else {
            throw GoogleOAuthError.missingCallbackURL
        }
        // First-wins: a callback URL that repeats a parameter name must not
        // trap — `Dictionary(uniqueKeysWithValues:)` crashes on duplicates.
        let values = Dictionary(
            queryItems.compactMap { item in item.value.map { (item.name, $0) } },
            uniquingKeysWith: { first, _ in first })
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

    nonisolated init(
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

    // MARK: Token endpoint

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

    nonisolated static func exchangeCode(
        code: String, verifier: String, clientID: String, redirectURI: String, session: URLSession
    ) async throws -> GoogleTokenBundle {
        let fields = [
            "client_id": clientID,
            "code": code,
            "code_verifier": verifier,
            "grant_type": "authorization_code",
            "redirect_uri": redirectURI,
        ]
        return try await postToken(fields: fields, session: session)
    }

    nonisolated static func refresh(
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

    nonisolated private static func postToken(
        fields: [String: String], session: URLSession
    ) async throws -> GoogleTokenBundle {
        guard let url = URL(string: googleTokenEndpoint) else {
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
            throw GoogleOAuthError.tokenExchangeFailed(errorMessage(from: data, statusCode: http.statusCode))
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

    /// Builds a user-facing message from a failed token-endpoint response:
    /// Google's `error_description` (or `error`) when the body is JSON, the
    /// raw body otherwise, and the status code as a last resort.
    nonisolated private static func errorMessage(from data: Data, statusCode: Int) -> String {
        if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            if let description = json["error_description"] as? String, !description.isEmpty {
                return description
            }
            if let error = json["error"] as? String, !error.isEmpty {
                return error
            }
        }
        if let body = String(data: data, encoding: .utf8), !body.isEmpty {
            return body
        }
        return "HTTP \(statusCode)"
    }

    /// application/x-www-form-urlencoded encoding: percent-encode everything
    /// outside the RFC 3986 unreserved set (alphanumerics and -._~).
    nonisolated private static func formEncoded(_ fields: [String: String]) -> Data {
        let allowed = CharacterSet(
            charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        let body = fields
            .map { key, value in
                "\(key)=\(value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value)"
            }
            .joined(separator: "&")
        return Data(body.utf8)
    }

    // MARK: Default consent runner (system browser)

    @MainActor
    private static func defaultConsent(url: URL, callbackScheme: String) async throws -> URL {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<URL, Error>) in
            let retainer = AuthSessionRetainer()
            let authSession = ASWebAuthenticationSession(
                url: url, callbackURLScheme: callbackScheme
            ) { [retainer] callbackURL, error in
                // Drop the strong reference as soon as the callback fires so
                // the session doesn't outlive the flow.
                defer { retainer.session = nil }
                if let error {
                    continuation.resume(throwing: GoogleOAuthError.consentFailed(error.localizedDescription))
                } else if let callbackURL {
                    continuation.resume(returning: callbackURL)
                } else {
                    continuation.resume(throwing: GoogleOAuthError.missingCallbackURL)
                }
            }
            // Keep the session alive from `start()` until the completion handler
            // fires. The session only retains the handler it was handed, and the
            // continuation body returns right after `start()`, so without this
            // external strong reference ARC can deallocate the session while the
            // user is still in the browser — and the callback never arrives (the
            // classic ASWebAuthenticationSession lifetime pitfall; AppAuth-iOS
            // and MSAL retain their sessions for the same reason).
            retainer.session = authSession
            authSession.presentationContextProvider = sharedPresentationContext
            do {
                try authSession.start()
            } catch {
                retainer.session = nil
                continuation.resume(throwing: GoogleOAuthError.consentFailed(error.localizedDescription))
            }
        }
    }
}

/// Holds an in-flight `ASWebAuthenticationSession` with a strong reference until
/// its completion handler fires. All access happens on the main thread (the
/// continuation body and the auth-session callback are both main-thread), so
/// `@unchecked Sendable` only silences capture-checking for the handler closure.
private final class AuthSessionRetainer: @unchecked Sendable {
    var session: ASWebAuthenticationSession?
}

/// Presents the auth session over the app's key window. The framework calls
/// `presentationAnchor` on the main thread, so `assumeIsolated` is safe here.
private final class KeyWindowPresentationContext: NSObject, ASWebAuthenticationPresentationContextProviding {
    nonisolated func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        MainActor.assumeIsolated {
            #if os(macOS)
            // macOS branch of KeyWindowPresentationContext.presentationAnchor(for:)
            NSApplication.shared.keyWindow
                ?? NSApplication.shared.windows.first(where: { $0.isVisible })
                ?? ASPresentationAnchor()
            #else
            UIApplication.shared.connectedScenes
                .compactMap { $0 as? UIWindowScene }
                .flatMap(\.windows)
                .first(where: \.isKeyWindow)
                ?? ASPresentationAnchor()
            #endif
        }
    }
}

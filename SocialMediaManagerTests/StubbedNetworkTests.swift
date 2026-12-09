//
//  StubbedNetworkTests.swift
//  SocialMediaManagerTests
//
//  Created by D on 2026-12-06.
//
//  All tests that drive StubURLProtocol live in ONE serialized outer suite:
//  the protocol's handler/lastRequest are static, and Swift Testing runs
//  separate suites in parallel, so per-suite .serialized alone is not enough.
//

import Foundation
import Testing
@testable import SocialMediaManager

@Suite(.serialized)
struct StubbedNetworkSuite {

    // MARK: - InstagramPublisher

    @MainActor
    @Suite struct InstagramPublisherTests {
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
                } else if url.contains("/me/media?") {
                    json = ["id": "c1"]; status = 200
                } else if url.contains("fields=status") {
                    json = ["status": "FINISHED"]; status = 200
                } else if url.contains("fields=permalink") {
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
            let host = FakeMediaHost()
            let publisher = InstagramPublisher(
                hostProvider: { _ in host }, session: stubSession(),
                mediaStore: MediaItemFixtures.store)
            let mediaData = Data("vid".utf8)
            let post = SocialMediaPost(
                title: "t", content: "cap",
                mediaItems: [try MediaItemFixtures.make(data: mediaData, type: .video)],
                selectedPlatforms: [.instagram])

            let result = try await publisher.publish(post: post, credentials: hostingCredential())

            #expect(result.status == .published, "unexpected failure: \(result.error)")
            #expect(result.postURL == "https://www.instagram.com/p/xyz/")
            #expect(host.uploads.count == 1)
            #expect(try Data(contentsOf: host.uploads[0].fileURL) == mediaData)
            #expect(host.deletes.count == 1, "hosted object is cleaned up after publish")
        }

        @Test func publish_failsWhenMediaFileMissing() async throws {
            queuedResponses()
            let publisher = InstagramPublisher(
                hostProvider: { _ in FakeMediaHost() }, session: stubSession(),
                mediaStore: MediaItemFixtures.store)
            let post = SocialMediaPost(
                title: "t", content: "cap",
                mediaItems: [MediaItem(filename: nil, type: .video)],
                selectedPlatforms: [.instagram])

            let result = try await publisher.publish(post: post, credentials: hostingCredential())

            #expect(result.status == .failed)
            #expect(result.error.lowercased().contains("missing"))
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
                hostProvider: { _ in FakeMediaHost() }, session: stubSession(),
                mediaStore: MediaItemFixtures.store)
            let post = SocialMediaPost(
                title: "t", content: "cap",
                mediaItems: [try MediaItemFixtures.make(data: Data("img".utf8), type: .image)],
                selectedPlatforms: [.instagram])

            let result = try await publisher.publish(post: post, credentials: hostingCredential())

            #expect(result.status == .failed)
            #expect(result.error.lowercased().contains("token"))
        }

        @Test func publish_failsForMultipleMediaItems() async throws {
            queuedResponses()
            let publisher = InstagramPublisher(
                hostProvider: { _ in FakeMediaHost() }, session: stubSession(),
                mediaStore: MediaItemFixtures.store)
            let post = SocialMediaPost(
                title: "t", content: "cap",
                mediaItems: [
                    try MediaItemFixtures.make(data: Data("a".utf8), type: .image),
                    try MediaItemFixtures.make(data: Data("b".utf8), type: .image),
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
                hostProvider: { _ in FakeMediaHost() }, session: stubSession(),
                mediaStore: MediaItemFixtures.store)
            let post = SocialMediaPost(
                title: "t", content: "cap",
                mediaItems: [try MediaItemFixtures.make(data: Data("img".utf8), type: .image)],
                selectedPlatforms: [.instagram])

            let result = try await publisher.publish(post: post, credentials: credential)

            #expect(result.status == .failed)
            #expect(result.error.lowercased().contains("hosting"))
        }
    }

    // MARK: - S3MediaHost

    @Suite struct S3MediaHostTests {
        private func makeConfig() -> InstagramHostingConfig {
            InstagramHostingConfig(
                apiEndpoint: "https://example.com", region: "us-east-1", bucket: "photos",
                accessKeyID: "AK", secretAccessKey: "SK",
                publicURLBase: "https://example.com/photos/{key}")
        }

        @Test func upload_putsSignedRequestAndReturnsPublicURL() async throws {
            StubURLProtocol.reset()
            StubURLProtocol.handler = { _ in
                (HTTPURLResponse(
                    url: URL(string: "https://example.com/x")!, statusCode: 200,
                    httpVersion: "HTTP/1.1", headerFields: nil)!, Data())
            }
            let host = S3MediaHost(config: makeConfig(), session: stubSession())
            let mediaData = Data("hello".utf8)
            let storedName = try MediaItemFixtures.store.save(data: mediaData, fileExtension: "jpg")
            let fileURL = try #require(MediaItemFixtures.store.url(for: storedName))

            let url = try await host.upload(fileURL: fileURL, filename: "a.jpg", contentType: "image/jpeg")

            #expect(url.absoluteString.hasPrefix("https://example.com/photos/"))
            #expect(url.absoluteString.hasSuffix(".jpg"))
            let request = try #require(StubURLProtocol.lastRequest)
            #expect(request.httpMethod == "PUT")
            #expect(request.value(forHTTPHeaderField: "Content-Type") == "image/jpeg")
            #expect(request.value(forHTTPHeaderField: "Authorization")?.hasPrefix("AWS4-HMAC-SHA256 ") == true)
            #expect(request.capturedBody() == mediaData)
        }

        @Test func delete_isBestEffortAndSilent() async throws {
            StubURLProtocol.reset()
            StubURLProtocol.handler = { _ in
                (HTTPURLResponse(
                    url: URL(string: "https://example.com/x")!, statusCode: 500,
                    httpVersion: "HTTP/1.1", headerFields: nil)!, Data())
            }
            let host = S3MediaHost(config: makeConfig(), session: stubSession())
            await host.delete(publicURL: URL(string: "https://example.com/photos/whatever")!)
            // No throw, no state: best-effort by contract.
        }
    }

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

        @Test func postToken_surfacesProviderErrorDescription() async throws {
            StubURLProtocol.reset()
            StubURLProtocol.handler = { _ in
                let body = #"{"error":"invalid_grant","error_description":"Bad Request"}"#
                return (self.tokenResponse(status: 400, body: body), Data(body.utf8))
            }
            do {
                _ = try await GoogleOAuthCoordinator.exchangeCode(
                    code: "c", verifier: "v", clientID: clientID,
                    redirectURI: redirect, session: stubSession())
                Issue.record("expected tokenExchangeFailed")
            } catch let error as GoogleOAuthError {
                let message = error.localizedDescription
                #expect(message.contains("Bad Request"))
                #expect(
                    !message.contains("{\"error\""),
                    "expected the parsed error_description, not the raw body: \(message)")
            }
        }
    }

    // MARK: - GoogleOAuthCoordinator.connect (consent + exchange glue)

    @MainActor
    @Suite struct GoogleOAuthConnectTests {
        private let clientID = "1234567890-abc123.apps.googleusercontent.com"

        @Test func connect_runsConsentThenExchangesCode() async throws {
            StubURLProtocol.reset()
            StubURLProtocol.handler = { _ in
                let body = #"{"access_token":"yt-access","expires_in":3600,"refresh_token":"yt-refresh"}"#
                return (HTTPURLResponse(
                    url: URL(string: "https://oauth2.googleapis.com/token")!, statusCode: 200,
                    httpVersion: "HTTP/1.1", headerFields: nil)!, Data(body.utf8))
            }
            // Fake consent runner: capture the auth URL, echo its `state` back in
            // the callback together with an authorization code.
            let coordinator = GoogleOAuthCoordinator(
                consentRunner: { url, scheme in
                    let components = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false))
                    let state = components.queryItems?.first(where: { $0.name == "state" })?.value ?? ""
                    return URL(string: "\(scheme):/oauth2redirect?code=test-code&state=\(state)")!
                },
                session: stubSession(),
                randomBytes: { [0x01, 0x02, 0x03] }
            )

            let bundle = try await coordinator.connect(clientID: clientID)

            #expect(bundle.accessToken == "yt-access")
            #expect(bundle.refreshToken == "yt-refresh")
            #expect(bundle.expiresAt > Date().addingTimeInterval(3500))
            let form = String(data: try #require(StubURLProtocol.lastRequest?.capturedBody()), encoding: .utf8) ?? ""
            #expect(form.contains("grant_type=authorization_code"))
            #expect(form.contains("code=test-code"))
        }
    }

    // MARK: - YouTubePublisher network flows

    /// Every publisher constructed in this suite injects `onTokenRefresh`: the publisher's
    /// DEFAULT write-back persists refreshed credentials to the REAL simulator keychain
    /// (apiKey_YouTube), polluting keychain state shared with UI tests on the same clone —
    /// the root cause of the 2026-12-08 PlatformSetupUITests full-run flake (YouTube
    /// spuriously "configured"). The no-op keeps stubbed flows hermetic; the write-back
    /// contract itself is covered by `publish_writesRefreshedCredentialBackViaOnTokenRefresh`.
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

        private func videoPost() throws -> SocialMediaPost {
            SocialMediaPost(
                title: "My Video", content: "desc",
                mediaItems: [try MediaItemFixtures.make(data: Data("bytes".utf8), type: .video)],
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
            // `initStatus: 401` applies to the FIRST resumable init only, so the
            // publisher's one authorized retry (with the refreshed token) succeeds.
            var initAttempts = 0
            return { request in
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
                    initAttempts += 1
                    let status = initStatus == 401 && initAttempts > 1 ? 200 : initStatus
                    let headers = status == 200 ? ["Location": "https://upload.example.com/session/1"] : nil
                    return respond(status, #"{"error":{"message":"Invalid Credentials"}}"#, headers: headers)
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
            let publisher = YouTubePublisher(session: stubSession(), onTokenRefresh: { _ in }, mediaStore: MediaItemFixtures.store)

            let result = try await publisher.publish(post: try videoPost(), credentials: youtubeCredential())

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
            let publisher = YouTubePublisher(session: stubSession(), onTokenRefresh: { _ in }, mediaStore: MediaItemFixtures.store)
            let post = try videoPost()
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
            let publisher = YouTubePublisher(session: stubSession(), onTokenRefresh: { _ in }, mediaStore: MediaItemFixtures.store)

            // Expires in 60s (< 5-minute window) => publisher refreshes before uploading.
            let result = try await publisher.publish(
                post: try videoPost(), credentials: youtubeCredential(accessToken: "yt-stale", expiresIn: 60))

            #expect(result.status == .published, "unexpected failure: \(result.error)")
            let initRequest = try #require(log.requests.first)
            #expect(initRequest.value(forHTTPHeaderField: "Authorization") == "Bearer yt-new")
        }

        @Test func publish_refreshesAndRetriesOnceOnUnauthorized() async throws {
            StubURLProtocol.reset()
            let log = RequestLog()
            StubURLProtocol.handler = standardHandler(initStatus: 401, onInit: { log.requests.append($0) })
            let publisher = YouTubePublisher(session: stubSession(), onTokenRefresh: { _ in }, mediaStore: MediaItemFixtures.store)

            let result = try await publisher.publish(
                post: try videoPost(), credentials: youtubeCredential(accessToken: "yt-stale"))

            #expect(result.status == .published, "unexpected failure: \(result.error)")
            #expect(result.postURL == "https://www.youtube.com/watch?v=vid123")
            // Exactly two resumable-init requests: the 401'd first attempt and one retry.
            #expect(log.requests.count == 2, "expected exactly one retry after 401, got \(log.requests.count)")
            #expect(log.requests[0].value(forHTTPHeaderField: "Authorization") == "Bearer yt-stale")
            #expect(log.requests[1].value(forHTTPHeaderField: "Authorization") == "Bearer yt-new",
                    "the retry must carry the refreshed token")
        }

        @Test func publish_failsWithReconnectMessageWhenRefreshFails() async throws {
            StubURLProtocol.reset()
            StubURLProtocol.handler = standardHandler(initStatus: 401, tokenStatus: 400)
            let publisher = YouTubePublisher(session: stubSession(), onTokenRefresh: { _ in }, mediaStore: MediaItemFixtures.store)

            let result = try await publisher.publish(post: try videoPost(), credentials: youtubeCredential())

            #expect(result.status == .failed)
            #expect(result.error.lowercased().contains("reconnect"))
        }

        @Test func publish_failsWithReconnectMessageWithoutRefreshToken() async throws {
            StubURLProtocol.reset()
            StubURLProtocol.handler = standardHandler(initStatus: 401)
            let publisher = YouTubePublisher(session: stubSession(), onTokenRefresh: { _ in }, mediaStore: MediaItemFixtures.store)

            let result = try await publisher.publish(
                post: try videoPost(), credentials: youtubeCredential(refreshToken: ""))

            #expect(result.status == .failed)
            #expect(result.error.lowercased().contains("reconnect"))
        }

        @Test func publish_writesRefreshedCredentialBackViaOnTokenRefresh() async throws {
            StubURLProtocol.reset()
            StubURLProtocol.handler = standardHandler()
            let recorder = CredentialRecorder()
            let publisher = YouTubePublisher(
                session: stubSession(),
                onTokenRefresh: { credential in recorder.credentials.append(credential) },
                mediaStore: MediaItemFixtures.store)

            // Expires in 60s (< 5-minute window) => publisher refreshes before uploading.
            let result = try await publisher.publish(
                post: try videoPost(), credentials: youtubeCredential(expiresIn: 60))

            #expect(result.status == .published, "unexpected failure: \(result.error)")
            let refreshed = try #require(recorder.credentials.last, "expected a token write-back")
            #expect(refreshed.accessToken == "yt-new", "the write-back must carry the new access token")
        }

        @Test func publish_failsWhenUploadSessionMissing() async throws {
            StubURLProtocol.reset()
            StubURLProtocol.handler = { _ in
                // 200 without a Location header.
                (HTTPURLResponse(
                    url: URL(string: "https://www.googleapis.com/upload/youtube/v3/videos")!,
                    statusCode: 200, httpVersion: "HTTP/1.1", headerFields: nil)!, Data())
            }
            let publisher = YouTubePublisher(session: stubSession(), onTokenRefresh: { _ in }, mediaStore: MediaItemFixtures.store)

            let result = try await publisher.publish(post: try videoPost(), credentials: youtubeCredential())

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

    /// Records credentials passed to the publisher's `onTokenRefresh` write-back.
    private final class CredentialRecorder: @unchecked Sendable {
        var credentials: [PlatformCredential] = []
    }
}

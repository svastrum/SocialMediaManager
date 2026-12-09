# Platform Credentials Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Replace the single `apiKey: String` parameter across the publishing layer with a typed `PlatformCredential` model that supports per-platform credential fields (API keys, OAuth tokens, access tokens, etc.).

**Architecture:** The existing `PlatformCredential` struct already has all needed fields (`apiKey`, `accessToken`, `refreshToken`, `oauthToken`, `oauthTokenSecret`, `extra`). We encode it as JSON in the Keychain. Each publisher reads the fields it needs. SettingsView shows platform-specific credential fields.

**Tech Stack:** Swift 6, SwiftUI, SwiftData, Keychain, JSON encoding/decoding

---

## Credential Mapping

Each platform stores its credentials as JSON in the Keychain under `platform.keychainKey`:

| Platform | `apiKey` | `accessToken` | `oauthToken` | `oauthTokenSecret` | `extra` |
|---|---|---|---|---|---|
| YouTube | API key | — | — | — | — |
| Facebook | — | Page Access Token | — | — | — |
| Instagram | App ID | User Access Token | — | — | `clientToken` = Client Token |
| Telegram | Bot token | — | — | — | `chatId` = Chat ID |
| TikTok | Client Key | Access Token | — | — | `clientSecret` = Client Secret |
| X (Twitter) | API Key | Access Token | — | — | `apiSecret`, `accessSecret` |

---

### Task 1: Make PlatformCredential Codable

**Files:**
- Modify: `SocialMediaManager/Logic/PlatformCredential.swift`

- [ ] **Step 1: Add Codable conformance and encode/decode helpers**

```swift
@MainActor
struct PlatformCredential: Codable {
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
```

- [ ] **Step 2: Verify it compiles**

Run: Build the project in Xcode (Cmd+B)
Expected: No compilation errors

- [ ] **Step 3: Commit**

```bash
git add SocialMediaManager/Logic/PlatformCredential.swift
git commit -m "feat: make PlatformCredential Codable with encode/decode helpers"
```

---

### Task 2: Update SocialMediaPublisher to use PlatformCredential

**Files:**
- Modify: `SocialMediaManager/Logic/SocialMediaPublisher.swift`

- [ ] **Step 1: Change Keychain loading to decode PlatformCredential**

Replace the current single-string Keychain loading:

```swift
func publish(post: SocialMediaPost) async throws {
    for platform in post.selectedPlatforms {
        if let publisher = publishers[platform] {
            print("Attempting to publish to \(platform.rawValue)...")

            // Retrieve credentials from Keychain
            guard let credentialData = KeychainHelper.load(key: platform.keychainKey),
                  let credentials = PlatformCredential.decode(from: credentialData) else {
                print("Error: No credentials found for \(platform.rawValue)")
                continue
            }

            try await publisher.publish(post: post, credentials: credentials)
        } else {
            print("No publisher found for platform: \(platform.rawValue)")
        }
    }
}
```

- [ ] **Step 2: Update PublishingService protocol signature**

Wait — first check the protocol. The protocol `PublishingService` has:
```swift
func publish(post: SocialMediaPost, apiKey: String) async throws
```

Change it to:
```swift
func publish(post: SocialMediaPost, credentials: PlatformCredential) async throws
```

- [ ] **Step 3: Update all publisher implementations**

Update every publisher's `publish` method signature from `apiKey: String` to `credentials: PlatformCredential`, and read the fields they need:

**YouTubePublisher** — uses `credentials.apiKey`
**FacebookPublisher** — uses `credentials.accessToken`
**InstagramPublisher** — uses `credentials.apiKey` (App ID), `credentials.extra?["clientToken"]`, `credentials.accessToken` (user token)
**TelegramPublisher** — uses `credentials.apiKey` (bot token), `credentials.extra?["chatId"]`
**TikTokPublisher** — uses `credentials.apiKey` (client key), `credentials.extra?["clientSecret"]`, `credentials.accessToken`
**XPublisher** — uses `credentials.apiKey` (API key), `credentials.extra?["apiSecret"]`, `credentials.accessToken` (access token), `credentials.extra?["accessSecret"]`

- [ ] **Step 4: Update test mocks**

Update `MockYouTubePublisher` and `MockFacebookPublisher` in `SocialMediaPublisherTests.swift` to use the new signature.

- [ ] **Step 5: Verify it compiles**

Run: Build the project in Xcode (Cmd+B)
Expected: No compilation errors

- [ ] **Step 6: Run tests**

Run: `xcodebuild test -scheme SocialMediaManager`
Expected: All tests pass (except the pre-existing UI test failure)

- [ ] **Step 7: Commit**

```bash
git add SocialMediaManager/Logic/SocialMediaPublisher.swift
git add SocialMediaManager/Logic/Publishers/*.swift
git add SocialMediaManagerTests/SocialMediaPublisherTests.swift
git commit -m "refactor: switch publishing layer from apiKey string to PlatformCredential model"
```

---

### Task 3: Update SettingsView for platform-specific credential fields

**Files:**
- Modify: `SocialMediaManager/CustomViews/SettingsView.swift`
- Modify: `SocialMediaManager/Logic/AppStrings.swift` (if needed for new labels)

- [ ] **Step 1: Change data model from `[SocialPlatform: String]` to `[SocialPlatform: PlatformCredential]`**

```swift
@State private var credentials: [SocialPlatform: PlatformCredential] = [:]
```

- [ ] **Step 2: Show platform-specific credential fields**

For each platform, show the fields it needs:

| Platform | Fields |
|---|---|
| YouTube | API Key |
| Facebook | Access Token |
| Instagram | App ID, Client Token, User Access Token |
| Telegram | Bot Token, Chat ID |
| TikTok | Client Key, Client Secret, Access Token |
| X (Twitter) | API Key, API Key Secret, Access Token, Access Token Secret |

Use `Section` per platform with `SecureField` for sensitive fields and regular `TextField` for non-sensitive ones (chat ID, app ID).

- [ ] **Step 3: Update load/save to encode/decode PlatformCredential**

```swift
private func loadCredentials() {
    for platform in SocialPlatform.allCases {
        if let data = KeychainHelper.load(key: platform.keychainKey),
           let credential = PlatformCredential.decode(from: data) {
            credentials[platform] = credential
        }
    }
}

private func saveCredentials() {
    for (platform, credential) in credentials {
        if let data = credential.encodeToKeychainData() {
            let status = KeychainHelper.save(key: platform.keychainKey, data: data)
            if status != noErr {
                print("Error saving credentials for \(platform.rawValue): \(status)")
            }
        }
    }
}
```

- [ ] **Step 4: Verify it compiles and looks right**

Run: Build the project (Cmd+B) and open SettingsView in preview or simulator
Expected: All credential fields render correctly

- [ ] **Step 5: Commit**

```bash
git add SocialMediaManager/CustomViews/SettingsView.swift
git commit -m "feat: show platform-specific credential fields in SettingsView"
```

---

### Task 4: Update tests for new credential-based API

**Files:**
- Modify: `SocialMediaManagerTests/SocialMediaPublisherTests.swift`

- [ ] **Step 1: Update setupPublisherWithAPIKeys to save PlatformCredential JSON**

```swift
private func setupPublisherWithCredentials() -> SocialMediaPublisher {
    let publisher = SocialMediaPublisher()
    for platform in SocialPlatform.allCases {
        let credential = PlatformCredential(apiKey: "test_key_\(platform.rawValue)")
        if let data = credential.encodeToKeychainData() {
            _ = KeychainHelper.save(key: platform.keychainKey, data: data)
        }
    }
    return publisher
}
```

- [ ] **Step 2: Update mock publishers to use PlatformCredential**

```swift
class MockYouTubePublisher: PublishingService {
    var publishCalled = false
    var lastPublishedPost: SocialMediaPost?
    var lastCredentials: PlatformCredential?

    func publish(post: SocialMediaPost, credentials: PlatformCredential) async throws {
        publishCalled = true
        lastPublishedPost = post
        lastCredentials = credentials
    }
}
```

Same pattern for `MockFacebookPublisher`.

- [ ] **Step 3: Update test assertions**

Change assertions from `lastApiKey == "..."` to `lastCredentials.accessToken == "..."` or `lastCredentials.apiKey == "..."` depending on the platform being tested.

- [ ] **Step 4: Verify tests pass**

Run: `xcodebuild test -scheme SocialMediaManager -only-testing:SocialMediaManagerTests/SocialMediaPublisherTests`
Expected: All publisher tests pass

- [ ] **Step 5: Commit**

```bash
git add SocialMediaManagerTests/SocialMediaPublisherTests.swift
git commit -m "test: update publisher tests for PlatformCredential-based API"
```

---

### Task 5: Implement remaining publisher stubs

**Files:**
- Modify: `SocialMediaManager/Logic/Publishers/YouTubePublisher.swift`
- Modify: `SocialMediaManager/Logic/Publishers/InstagramPublisher.swift`
- Modify: `SocialMediaManager/Logic/Publishers/TikTokPublisher.swift`
- Modify: `SocialMediaManager/Logic/Publishers/XPublisher.swift`

- [ ] **Step 1: Implement YouTubePublisher**

Uses `credentials.apiKey` with YouTube Data API v3:
- Text/Description: POST to `https://www.googleapis.com/upload/youtube/v3/videos?part=snippet`
- Video upload: multipart upload to the same endpoint

Add `YouTubeError` enum, `import os`, `Logger`, proper error handling.

- [ ] **Step 2: Implement InstagramPublisher**

Uses `credentials.apiKey` (App ID), `credentials.extra?["clientToken"]` (Client Token), `credentials.accessToken` (user token):
- Media upload: POST to `/instagram-basic-display/v1.0/me/media` with image/video data
- Publish media: POST to `/instagram-basic-display/v1.0/me/media_publish` with `creation_id`
- OAuth 2.0 query params: `app_id`, `access_token`

Add `InstagramError` enum, `import os`, `Logger`.

- [ ] **Step 3: Implement TikTokPublisher**

Uses `credentials.apiKey` (Client Key), `credentials.extra?["clientSecret"]` (Client Secret), `credentials.accessToken`:
- POST to `https://open.tiktokapis.com/v2/post/publish/content/feed/` with JWT auth (sign with client key + secret)
- Body: `access_token` + `publish_info` with video URL

Add `TikTokError` enum, `import os`, `Logger`.

- [ ] **Step 4: Implement XPublisher (Twitter)**

Uses `credentials.apiKey` (API Key), `credentials.extra?["apiSecret"]`, `credentials.accessToken` (Access Token), `credentials.extra?["accessSecret"]`:
- POST to `https://api.twitter.com/2/tweets` with OAuth 1.0a signature
- Body: `{ "text": "..." }`

Add `XError` enum, `import os`, `Logger`, OAuth 1.0a signing helper.

- [ ] **Step 5: Verify everything compiles and tests pass**

Run: `xcodebuild test -scheme SocialMediaManager`
Expected: All tests pass

- [ ] **Step 6: Commit**

```bash
git add SocialMediaManager/Logic/Publishers/*.swift
git commit -m "feat: implement YouTube, Instagram, TikTok, and X publishers"
```

---

### Task 6: Final cleanup and verification

**Files:**
- All modified files

- [ ] **Step 1: Full build**

Run: Build the project (Cmd+B)
Expected: Clean build, no warnings

- [ ] **Step 2: Full test suite**

Run: `xcodebuild test -scheme SocialMediaManager`
Expected: All tests pass (except pre-existing UI test)

- [ ] **Step 3: Commit any remaining changes**

```bash
git add -A
git commit -m "chore: final cleanup after PlatformCredential migration"
```

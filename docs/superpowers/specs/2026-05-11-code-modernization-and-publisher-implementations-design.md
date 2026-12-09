# Code Modernization and Publisher Implementations Design

**Date:** 2026-05-11
**Status:** Approved
**Scope:** Full codebase modernization + 5 platform publisher implementations

## Overview

SocialMediaManager is an iOS app built with SwiftUI and SwiftData that publishes posts to 6 social media platforms. Currently, only Telegram is fully implemented; YouTube, Facebook, Instagram, X/Twitter, and TikTok are stubs. Additionally, the codebase has numerous violations of the project's AGENTS.md and CLAUDE.md guidelines.

This design covers two phases:
1. Code modernization to fix all guideline violations
2. Full API implementations for the 5 remaining publishers

## Phase 1: Code Modernization

### 1. Force unwrap / force cast elimination

| File | Line | Current | Fix |
|------|------|---------|-----|
| SocialMediaPost.swift | 53 | `sampleData.first!` | `sampleData.first ?? sampleData[0]` |
| KeychainHelper.swift | 29 | `kCFBooleanTrue!` | `true as CFBoolean` |
| KeychainHelper.swift | 38 | `dataTypeRef as! Data?` | `dataTypeRef as? Data ?? nil` |
| TelegramPublisher.swift | 31 | `components.last!` | `components.last ?? ""` |
| TelegramPublisher.swift | 55 | `try JSONSerialization.data(...)` | `do/catch` with explicit error propagation |
| TelegramPublisher.swift | 82-98 | 8x `.data(using: .utf8)!` | Internal helper with safe fallback |
| PostEntryView.swift | 300, 304 | `try? await item.loadTransferable(...)` | `do/catch` with user-visible error |

### 2. Deprecated SwiftUI APIs

| File | Line | Current | Fix |
|------|------|---------|-----|
| PostEntryView.swift | 54 | `.cornerRadius(10)` | `.clipShape(RoundedRectangle(cornerRadius: 10))` |
| PostsView.swift | 61 | `.navigationTitle(Text(...))` | `.navigationTitle(AppStrings.PostsView.navigationTitle)` |
| PostEntryView.swift | 27 | `.navigationTitle(Text(...))` | `.navigationTitle(AppStrings.PostEntry.navigationTitle)` |
| PostDetailView.swift | 29-30 | `Image(systemName: "trash")` without text | `Button(role: .destructive, "Delete Post", systemImage: "trash")` |

### 3. Dynamic Type / hardcoded sizes

| File | Line | Current | Fix |
|------|------|---------|-----|
| PostEntryView.swift | 128 | `.font(.caption2)` | `.font(.caption)` |
| PostEntryView.swift | 187 | `.font(.system(size: 64, ...))` | `.font(.system(.largeTitle, weight: .bold))` |
| PostEntryView.swift | 189, 204, 234, 252, 267, 283 | `.frame(height: 250/150)` | Layout-driven or container-relative sizing |

### 4. Structural improvements

| File | Line | Current | Fix |
|------|------|---------|-----|
| PostHexagonView.swift | 54-67 | `contentStack() -> some View` computed property | Extract to `struct ContentStack: View` |
| PostEntryView.swift | 197-198 | `Array(previewMediaItems.enumerated())` | `previewMediaItems.enumerated()` |
| SocialMediaPublisher.swift | 11 | Missing `@MainActor` | Add `@MainActor` to class |

### 5. Test cleanup

| File | Line | Issue | Fix |
|------|------|-------|-----|
| SocialMediaManagerTests.swift | 26 | Dead assertion (`timestamp` always non-nil) | Remove `#expect(mediaItem.timestamp != nil)` |

### 6. Data sample fix

| File | Line | Issue | Fix |
|------|------|-------|-----|
| SocialMediaPost.swift | 55-56 | `textOnlySample` and `longContentSample` both point to index 1 | Use distinct sample indices |

## Phase 2: Publisher Implementations

### Architecture

Each publisher implements the `PublishingService` protocol:
```swift
protocol PublishingService {
    func publish(post: SocialMediaPost, apiKey: String) async throws
}
```

All publishers use `URLSession` for HTTP requests. No external dependencies.

Each publisher has:
- Structured error type conforming to `LocalizedError`
- Proper auth handling (API key / OAuth token)
- Media upload support (text-only, image, video)
- Comprehensive error handling with user-visible messages
- Logging via `OSLog`

### 2A. Facebook (`FacebookPublisher`)

- **Auth:** `apiKey` is a Facebook Access Token
- **Endpoints:**
  - Photo: `POST /{version}/me/photos` (multipart)
  - Video: `POST /{version}/me/videos` (multipart, supports chunked upload)
  - Text: `POST /{version}/me/feed` (JSON body)
- **Flow:** Upload media first, then post with media reference. For text-only, post directly.
- **Error handling:** Token expiry (401), permission denied (403), invalid file format, rate limiting (429), batch job status polling for async uploads

### 2B. Instagram (`InstagramPublisher`)

- **Auth:** `apiKey` is an Instagram Access Token (obtained via Facebook OAuth with `instagram_basic`, `instagram_publish` scopes)
- **Endpoints:**
  - Media container: `POST /v23.0/{ig-user-id}/media`
  - Publish: `POST /v23.0/{ig-user-id}/publish`
- **Flow:** Upload media container with URL, then publish referencing the container. Requires valid Instagram Business account linked to Facebook.
- **Error handling:** Token expiry, account not linked to Facebook, media upload failures, container processing timeouts

### 2C. TikTok (`TikTokPublisher`)

- **Auth:** `apiKey` is a TikTok OAuth access token
- **Endpoints:**
  - Media upload: `POST https://open.tiktokapi.com/v1/post/post/upload_create`
  - Post creation: `POST https://open.tiktokapi.com/v1/post/post/create`
- **Flow:** Upload media first (returns media_id), then create post with media_id.
- **Error handling:** Token expiry, account not API-approved, upload failures, content policy violations, rate limiting

### 2D. X/Twitter (`XPublisher`)

- **Auth:** `apiKey` is a Twitter API key (Bearer token for v2)
- **Endpoints:**
  - Media upload: `POST https://api.twitter.com/2/media` (multipart)
  - Tweet creation: `POST https://api.twitter.com/2/tweets` (JSON with media.media_ids)
- **Flow:** Upload media (returns media_id), then create tweet referencing media_id. For text-only, post directly.
- **Error handling:** Rate limiting (429 with retry-after), token issues, media upload failures (max 4 images, 140-char limit for basic, 280 for premium), invalid media format

### 2E. YouTube (`YouTubePublisher`)

- **Auth:** `apiKey` is a YouTube API key (or OAuth token with upload scope)
- **Endpoints:**
  - Video upload: `POST https://www.googleapis.com/upload/youtube/v3/videos?part=snippet,status`
  - Thumbnail: `POST https://www.googleapis.com/upload/youtube/v3/videos/{videoId}/thumbnail`
  - Playlist: `GET https://www.googleapis.com/youtube/v3/playlists` (to find upload playlist)
- **Flow:** For video posts, upload video file then set metadata. For image posts, upload as a short video (YouTube doesn't support image-only posts natively).
- **Error handling:** Quota exceeded, invalid credentials, upload failures, content ID claims, video processing delays

## Testing Strategy

- Each publisher will have a mock implementation for unit tests (similar to existing `SocialMediaPublisherTests`)
- Integration tests will verify the orchestrator calls the correct publisher for each platform
- Code modernization changes will be verified by existing test suite passing

## Implementation Order

1. Code modernization (Phase 1) - single pass
2. Facebook publisher
3. Instagram publisher
4. TikTok publisher
5. X/Twitter publisher
6. YouTube publisher

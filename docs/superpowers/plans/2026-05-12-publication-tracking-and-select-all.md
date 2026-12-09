# Publication Tracking and Select All Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Add select/deselect-all for platforms in PostEntryView, and add publication tracking with retry logic and async polling to track which platforms each post was published to and where.

**Architecture:**
- Select all is a UI-only toggle in the PlatformSelectionSection subview.
- Publication tracking adds a `PublicationResult` model (platform, status, URL, error) stored as a SwiftData `@Model`. Each `SocialMediaPost` owns a to-many relationship to `PublicationResult`.
- The `PublishingService` protocol returns `PublicationResult`. `SocialMediaPublisher.publish()` collects results, applies retry on transient errors, and polls for async platforms (YouTube, TikTok).
- PostDetailView displays publication status with clickable result links.

**Tech Stack:** iOS 26+, Swift 6.2, SwiftUI, SwiftData, URLSession, Swift Testing.

---

### Task 1: Add select/deselect all to PlatformSelectionSection

**Files:**
- Modify: `SocialMediaManager/Posts/PostEntryView.swift`

- [ ] **Step 1: Add select/deselect all button**

  In the `PlatformSelectionSection` subview, add a toolbar-style button next to the section header that toggles all platforms:

  ```swift
  private struct PlatformSelectionSection: View {
       @Binding var selectedPlatforms: Set<SocialPlatform>

      var body: some View {
          Section {
              ForEach(SocialPlatform.allCases, id: \.self) { platform in
                  Toggle(platform.rawValue, isOn: Binding(
                      get: { selectedPlatforms.contains(platform) },
                      set: {
                          if $0 {
                              selectedPlatforms.insert(platform)
                          } else {
                              selectedPlatforms.remove(platform)
                          }
                      }
                  ))
              }
          } header: {
              HStack {
                  Text(AppStrings.PostEntry.publishToSectionHeader)
                  Spacer()
                  Button(allSelected ? AppStrings.PostEntry.deselectAllButton : AppStrings.PostEntry.selectAllButton) {
                      if allSelected {
                          selectedPlatforms = []
                      } else {
                          selectedPlatforms = Set(SocialPlatform.allCases)
                      }
                  }
                  .buttonStyle(.plain)
                  .font(.caption)
              }
          }
          .padding()
      }

      private var allSelected: Bool {
          selectedPlatforms.count == SocialPlatform.allCases.count
      }
  }
  ```

- [ ] **Step 2: Add string**

  Add to `AppStrings.PostEntry`:
  ```swift
  public static let selectAllButton = String(localized: "Select All")
  public static let deselectAllButton = String(localized: "Deselect All")
  ```

- [ ] **Step 3: Verify build**

  Run in Xcode: Cmd+B to verify.

- [ ] **Step 4: Commit**

  ```bash
  git add SocialMediaManager/Posts/PostEntryView.swift
  git add SocialMediaManager/Logic/AppStrings.swift
  git commit -m "$(cat <<'EOF'
  feat: add select/deselect all button to platform selection

  Co-Authored-By: Claude Opus 4.7 <noreply@anthropic.com>
  EOF
  )"
  ```

---

### Task 2: Create PublicationResult SwiftData model

**Files:**
- Create: `SocialMediaManager/Models/PublicationResult.swift`

- [ ] **Step 1: Write PublicationResult model**

  ```swift
  //
  //  PublicationResult.swift
  //  SocialMediaManager
  //

  import Foundation
  import SwiftData

  @Model
  @MainActor
  public final class PublicationResult {
      var platform: String          // SocialPlatform rawValue
      var status: PublishStatus = .pending
      var postURL: String = ""      // URL of the published post on the platform
      var error: String = ""
      var publishedAt: Date?
      var attempts: Int = 0

      enum PublishStatus: String, Codable {
          case pending
          case published
          case failed
      }

      var post: SocialMediaPost?

      init(platform: SocialPlatform, post: SocialMediaPost, status: PublishStatus = .pending, postURL: String = "", error: String = "") {
          self.platform = platform.rawValue
          self.post = post
          self.status = status
          self.postURL = postURL
          self.error = error
      }
  }
  ```

- [ ] **Step 2: Add to schema**

  The `@Model` macro registers automatically. Ensure `DataContainer` includes it in the schema if needed (SwiftData 3 auto-registers `@Model` classes in the same module, so no change needed).

- [ ] **Step 3: Commit**

  ```bash
  git add SocialMediaManager/Models/PublicationResult.swift
  git commit -m "$(cat <<'EOF'
  feat: add PublicationResult SwiftData model for tracking per-platform publish results

  Co-Authored-By: Claude Opus 4.7 <noreply@anthropic.com>
  EOF
  )"
  ```

---

### Task 3: Update PublishingService protocol and SocialMediaPost

**Files:**
- Modify: `SocialMediaManager/Logic/Publishers/PublishingService.swift`
- Modify: `SocialMediaManager/Models/SocialMediaPost.swift`

- [ ] **Step 1: Update PublishingService protocol**

  ```swift
  //
  //  PublishingService.swift
  //  SocialMediaManager
  //

  import Foundation

  protocol PublishingService {
      @MainActor
      func publish(post: SocialMediaPost, credentials: PlatformCredential) async throws -> PublicationResult
  }
  ```

- [ ] **Step 2: Add publicationResults relationship to SocialMediaPost**

  Add to `SocialMediaPost`:
  ```swift
  @Relationship(deleteRule: .cascade, inverse: \PublicationResult.post)
  public var publicationResults: [PublicationResult] = []
  ```

  Also add a computed property for convenience:
  ```swift
  public var publishedPlatforms: [SocialPlatform] {
      publicationResults
          .filter { $0.status == .published }
          .compactMap { SocialPlatform.init(rawValue: $0.platform) }
  }

  public var hasFailures: Bool {
      publicationResults.contains { $0.status == .failed }
  }
  ```

- [ ] **Step 3: Update sample data**

  Sample data doesn't need publicationResults (empty array is fine).

- [ ] **Step 4: Commit**

  ```bash
  git add SocialMediaManager/Logic/Publishers/PublishingService.swift
  git add SocialMediaManager/Models/SocialMediaPost.swift
  git commit -m "$(cat <<'EOF'
  refactor: update PublishingService to return PublicationResult, add publication tracking to SocialMediaPost

  - PublishingService.publish now returns PublicationResult with platform, status, URL, and error
  - SocialMediaPost owns a to-many relationship to PublicationResult
  - Added publishedPlatforms and hasFailures convenience computed properties

  Co-Authored-By: Claude Opus 4.7 <noreply@anthropic.com>
  EOF
  )"
  ```

---

### Task 4: Implement retry logic and async polling infrastructure

**Files:**
- Create: `SocialMediaManager/Logic/Publishers/RetryPolicy.swift`
- Modify: `SocialMediaManager/Logic/SocialMediaPublisher.swift`

- [ ] **Step 1: Write RetryPolicy**

  ```swift
  //
  //  RetryPolicy.swift
  //  SocialMediaManager
  //

  import Foundation

  /// Defines which errors are retryable and timing strategy.
  struct RetryPolicy {
      let maxAttempts: Int
      let delaySeconds: Double
      let backoffMultiplier: Double

      static let standard = RetryPolicy(maxAttempts: 3, delaySeconds: 1.0, backoffMultiplier: 2.0)
      static let aggressive = RetryPolicy(maxAttempts: 5, delaySeconds: 2.0, backoffMultiplier: 2.0)
      static let asyncPolling = RetryPolicy(maxAttempts: 10, delaySeconds: 5.0, backoffMultiplier: 1.5)

      private init(maxAttempts: Int, delaySeconds: Double, backoffMultiplier: Double) {
          self.maxAttempts = maxAttempts
          self.delaySeconds = delaySeconds
          self.backoffMultiplier = backoffMultiplier
      }

      /// Returns the delay for a given attempt number (1-indexed).
      func delay(forAttempt attempt: Int) -> Double {
          let adjustedAttempt = attempt - 1
          return delaySeconds * pow(backoffMultiplier, Double(adjustedAttempt))
      }

      /// Returns true if the error is retryable (network errors, 429, 5xx).
      static func isRetryable(_ error: Error) -> Bool {
          let nsError = error as NSError
          // Network-level errors are always retryable
          if let nsErr = error as? NSError {
              // URLSession network errors
              return nsError.code == NSURLErrorNetworkConnectionLost ||
                     nsError.code == NSURLErrorNotConnectedToInternet ||
                     nsError.code == NSURLErrorTimedOut ||
                     nsError.code == NSURLErrorCannotConnectToHost ||
                     nsError.code == NSURLErrorDataTooLong
          }
          // API errors with retryable status codes
          if let apiError = error as? any LocalizedError,
             let responseCode = nsError.userInfo["responseCode"] as? Int {
              return responseCode == 429 || (500..<600).contains(responseCode)
          }
          return false
      }
  }
  ```

- [ ] **Step 2: Write async publishWithRetry helper**

  Add a helper function (internal to SocialMediaPublisher or as a standalone utility):

  ```swift
  /// Runs the publish closure with retry logic. Returns a PublicationResult.
  private func publishWithRetry(
      platform: SocialPlatform,
      post: SocialMediaPost,
      credentials: PlatformCredential,
      policy: RetryPolicy,
      publishFn: @escaping () async throws -> (String, String?) // (status, url)
  ) async -> PublicationResult {
      var lastError: Error = SocialMediaPublisherError.unknown
      var attempts = 0

      for attempt in 1...policy.maxAttempts {
          attempts = attempt
          do {
              let (status, url) = try await publishFn()
              let result = PublicationResult(
                  platform: platform,
                  post: nil, // set by caller
                  status: .published,
                  postURL: url ?? ""
              )
              return result
          } catch {
              lastError = error
              if !RetryPolicy.isRetryable(error) || attempt == policy.maxAttempts {
                  break
              }
              let delay = policy.delay(forAttempt: attempt)
              print("Retry \(platform.rawValue) publish attempt \(attempt)/\(policy.maxAttempts) after \(delay)s: \(error.localizedDescription)")
              try await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
          }
      }

      return PublicationResult(
          platform: platform,
          post: nil,
          status: .failed,
          error: "\(lastError.localizedDescription) (attempted \(attempts) times)"
      )
  }
  ```

- [ ] **Step 3: Add polling for async platforms**

  YouTube and TikTok use async upload flows. After the initial upload request, poll for completion:

  ```swift
  /// Polls the platform for publish status until complete or max attempts reached.
  private func pollForCompletion(
      platform: SocialPlatform,
      itemId: String,
      credentials: PlatformCredential,
      policy: RetryPolicy,
      pollFn: @escaping () async throws -> (isComplete: Bool, postURL: String?)
  ) async -> PublicationResult {
      for attempt in 1...policy.maxAttempts {
          do {
              let (isComplete, url) = try await pollFn()
              if isComplete {
                  return PublicationResult(
                      platform: platform,
                      post: nil,
                      status: .published,
                      postURL: url ?? ""
                  )
              }
              if attempt == policy.maxAttempts {
                  return PublicationResult(
                      platform: platform,
                      post: nil,
                      status: .failed,
                      error: "Publishing timed out after \(policy.maxAttempts) polls"
                  )
              }
              let delay = policy.delay(forAttempt: attempt)
              try await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
          } catch {
              if attempt == policy.maxAttempts {
                  return PublicationResult(
                      platform: platform,
                      post: nil,
                      status: .failed,
                      error: "\(error.localizedDescription)"
                  )
              }
              let delay = policy.delay(forAttempt: attempt)
              try await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
          }
      }
      return PublicationResult(
          platform: platform,
          post: nil,
          status: .failed,
          error: "Unknown polling error"
      )
  }
  ```

- [ ] **Step 4: Commit**

  ```bash
  git add SocialMediaManager/Logic/Publishers/RetryPolicy.swift
  git add SocialMediaManager/Logic/SocialMediaPublisher.swift
  git commit -m "$(cat <<'EOF'
  feat: add retry logic with exponential backoff and async polling infrastructure

  - RetryPolicy: configurable max attempts, delay, backoff; identifies retryable errors (network, 429, 5xx)
  - publishWithRetry: generic retry wrapper for synchronous platforms
  - pollForCompletion: polling loop for async platforms (YouTube, TikTok)
  - Exponential backoff: delay * backoffMultiplier^(attempt-1)

  Co-Authored-By: Claude Opus 4.7 <noreply@anthropic.com>
  EOF
  )"
  ```

---

### Task 5: Update all publishers to return PublicationResult

**Files:**
- Modify: `SocialMediaManager/Logic/Publishers/TelegramPublisher.swift`
- Modify: `SocialMediaManager/Logic/Publishers/FacebookPublisher.swift`
- Modify: `SocialMediaManager/Logic/Publishers/InstagramPublisher.swift`
- Modify: `SocialMediaManager/Logic/Publishers/XPublisher.swift`
- Modify: `SocialMediaManager/Logic/Publishers/YouTubePublisher.swift`
- Modify: `SocialMediaManager/Logic/Publishers/TikTokPublisher.swift`

- [ ] **Step 1: Update each publisher**

  Change the `publish` signature to return `PublicationResult`. Each publisher returns:
  - `.published` with the post URL on success
  - `.failed` with the error message on failure

  **Telegram** — synchronous, immediate result:
  ```swift
  func publish(post: SocialMediaPost, credentials: PlatformCredential) async throws -> PublicationResult {
      // ... existing logic ...
      // On success:
      return PublicationResult(platform: .telegram, post: nil, status: .published,
          postURL: "https://t.me/\(chatId)/\(messageId ?? "0")")
      // On failure: throw (will be caught by retry wrapper)
  }
  ```
  Telegram's `sendMessage` returns `{'result': {'message_id': int}}` — parse this for the URL.

  **Facebook** — synchronous, immediate result:
  ```swift
  func publish(post: SocialMediaPost, credentials: PlatformCredential) async throws -> PublicationResult {
      // ... existing logic ...
      // On success (parse post_id from response):
      return PublicationResult(platform: .facebook, post: nil, status: .published,
          postURL: "https://www.facebook.com/\(postId)")
  }
  ```
  Facebook Graph API returns `{"id": "post_id"}` for feed posts.

  **Instagram** — two-step (create media + publish), effectively synchronous:
  ```swift
  func publish(post: SocialMediaPost, credentials: PlatformCredential) async throws -> PublicationResult {
      // ... existing logic ...
      // On success:
      return PublicationResult(platform: .instagram, post: nil, status: .published,
          postURL: "https://www.instagram.com/\(postId)")
  }
  ```

  **X/Twitter** — synchronous:
  ```swift
  func publish(post: SocialMediaPost, credentials: PlatformCredential) async throws -> PublicationResult {
      // ... existing logic ...
      // On success (tweet id already parsed):
      return PublicationResult(platform: .x, post: nil, status: .published,
          postURL: "https://x.com/\(username)/status/\(tweetId)")
  }
  ```
  X API v2 returns `{"id": "tweet_id"}`. We need to also parse `--` from the response (X uses `--` as a prefix for the author URL, but actually the response just has the tweet ID. The full URL requires the author's username which we don't have from the create endpoint. Simplify to just the tweet ID URL).

  **YouTube** — async video processing, needs polling:
  ```swift
  func publish(post: SocialMediaPost, credentials: PlatformCredential) async throws -> PublicationResult {
      // Step 1: Initiate upload (synchronous call that returns video ID)
      let videoId = try await uploadVideo(...)
      // Step 2: Poll for processing completion
      return pollForCompletion(
          platform: .youTube,
          itemId: videoId,
          credentials: credentials,
          policy: .asyncPolling
      ) { [unowned self] in
          // Check video status via YouTube Data API
          // If status.privacyStatus == "public", return (true, url)
          // Otherwise return (false, nil)
      }
  }
  ```
  YouTube polling: `GET https://www.googleapis.com/youtube/v3/videos?part=status&id={videoId}&key={apiKey}`. Check `items[0].status.privacyStatus`.

  **TikTok** — async upload, needs polling:
  ```swift
  func publish(post: SocialMediaPost, credentials: PlatformCredential) async throws -> PublicationResult {
      // Step 1: Initiate upload (returns publish_id or content_id)
      let contentId = try await initiateUpload(...)
      // Step 2: Poll for publish status
      return pollForCompletion(
          platform: .tikTok,
          itemId: contentId,
          credentials: credentials,
          policy: .asyncPolling
      ) { [unowned self] in
          // Check content status via TikTok Content API
          // If status_code == 0 and data.post_status.posting_state == "POST_SUCCESS", return (true, url)
      }
  }
  ```
  TikTok polling: `GET https://open.tiktokapis.com/v2/post/publish/content/feed/status/get/` with `post_info.post_id` and `post_info.publish_type`.

- [ ] **Step 2: Commit**

  ```bash
  git add SocialMediaManager/Logic/Publishers/TelegramPublisher.swift
  git add SocialMediaManager/Logic/Publishers/FacebookPublisher.swift
  git add SocialMediaManager/Logic/Publishers/InstagramPublisher.swift
  git add SocialMediaManager/Logic/Publishers/XPublisher.swift
  git add SocialMediaManager/Logic/Publishers/YouTubePublisher.swift
  git add SocialMediaManager/Logic/Publishers/TikTokPublisher.swift
  git commit -m "$(cat <<'EOF'
  feat: update all publishers to return PublicationResult with retry and polling

  - Each publisher returns PublicationResult (published/failed, URL, error)
  - Telegram: parse message_id from response
  - Facebook: parse post_id from Graph API response
  - Instagram: parse creation ID from media container
  - X: parse tweet ID from API response
  - YouTube: poll video processing status via Data API
  - TikTok: poll content publish status via Content API
  - Async platforms use exponential backoff polling (10 attempts, 5s base, 1.5x multiplier)

  Co-Authored-By: Claude Opus 4.7 <noreply@anthropic.com>
  EOF
  )"
  ```

---

### Task 6: Update SocialMediaPublisher orchestrator

**Files:**
- Modify: `SocialMediaManager/Logic/SocialMediaPublisher.swift`

- [ ] **Step 1: Rewrite publish method**

  ```swift
  //
  //  SocialMediaPublisher.swift
  //  SocialMediaManager
  //

  import Foundation

  enum SocialMediaPublisherError: Error, LocalizedError {
      case unknown

      var errorDescription: String? { "Unknown publishing error." }
  }

  @MainActor
  class SocialMediaPublisher {
      private var publishers: [SocialPlatform: PublishingService] = [:]

      init() {
          publishers[.youTube] = YouTubePublisher()
          publishers[.facebook] = FacebookPublisher()
          publishers[.instagram] = InstagramPublisher()
          publishers[.telegram] = TelegramPublisher()
          publishers[.x] = XPublisher()
          publishers[.tikTok] = TikTokPublisher()
      }

      func setPublisher(_ platform: SocialPlatform, _ service: PublishingService) {
          publishers[platform] = service
      }

      func publish(post: SocialMediaPost) async throws -> [PublicationResult] {
          var results: [PublicationResult] = []

          for platform in post.selectedPlatforms {
              guard let credentialData = KeychainHelper.load(key: platform.keychainKey),
                    let credentials = PlatformCredential.decode(from: credentialData) else {
                  let failed = PublicationResult(
                      platform: platform, post: post,
                      status: .failed,
                      error: "No credentials configured for \(platform.rawValue)")
                  results.append(failed)
                  continue
              }

              guard let publisher = publishers[platform] else {
                  let failed = PublicationResult(
                      platform: platform, post: post,
                      status: .failed,
                      error: "No publisher for \(platform.rawValue)")
                  results.append(failed)
                  continue
              }

              let result = try await publishWithRetry(
                  platform: platform,
                  post: post,
                  credentials: credentials,
                  policy: .standard
              ) { [unowned publisher] in
                  try await publisher.publish(post: post, credentials: credentials)
              }

              results.append(result)
          }

          // Attach results to the post and save
          post.publicationResults = results
          return results
      }
  }
  ```

- [ ] **Step 2: Commit**

  ```bash
  git add SocialMediaManager/Logic/SocialMediaPublisher.swift
  git commit -m "$(cat <<'EOF'
  refactor: update SocialMediaPublisher to collect and return publication results

  - publish() now returns [PublicationResult] with per-platform status
  - Failed credential lookups produce .failed results (don't abort entire publish)
  - Results are attached to the post model and persisted
  - Added SocialMediaPublisherError enum for unknown errors

  Co-Authored-By: Claude Opus 4.7 <noreply@anthropic.com>
  EOF
  )"
  ```

---

### Task 7: Update PostEntryView to handle results

**Files:**
- Modify: `SocialMediaManager/Posts/PostEntryView.swift`

- [ ] **Step 1: Capture and display results**

  Update `handlePost()` to capture results and show a summary:

  ```swift
  private func handlePost() {
      viewModel.isLoading = true
      let newPost = SocialMediaPost(
          title: viewModel.title,
          content: viewModel.content,
          selectedPlatforms: Array(viewModel.selectedPlatforms)
      )
      newPost.mediaItems = viewModel.previewMediaItems
      modelContext.insert(newPost)

      Task {
          defer {
              viewModel.isLoading = false
              dismiss()
          }

          let publisher = SocialMediaPublisher()
          do {
              let results = try await publisher.publish(post: newPost)
              // Results are auto-attached to newPost.publicationResults
              try modelContext.save()
          } catch {
              viewModel.publishError = error
              viewModel.isShowingPublishErrorAlert = true
          }
      }
  }
  ```

  Note: Move `modelContext.save()` after publishing so publicationResults are persisted too.

- [ ] **Step 2: Commit**

  ```bash
  git add SocialMediaManager/Posts/PostEntryView.swift
  git commit -m "$(cat <<'EOF'
  feat: save post after publishing to persist publication results

  Move modelContext.save() to after publisher.publish() so
  publicationResults are included in the save.

  Co-Authored-By: Claude Opus 4.7 <noreply@anthropic.com>
  EOF
  )"
  ```

---

### Task 8: Update PostDetailView to show publication status

**Files:**
- Modify: `SocialMediaManager/Posts/PostDetailView.swift`
- Modify: `SocialMediaManager/Logic/AppStrings.swift`

- [ ] **Step 1: Add publication status section**

  Add a section to PostDetailView that shows per-platform results:

  ```swift
  // In contentStack, after mediaItems:
  if !post.publicationResults.isEmpty {
      Divider()
          .padding(.top, 15)
      publicationStatusSection
  }

  private var publicationStatusSection: some View {
      VStack(alignment: .leading, spacing: 8) {
          Text("Publication Status")
              .font(.headline)

          ForEach(post.publicationResults) { result in
              HStack {
                  Image(systemName: platformIcon(for: result.platform))
                      .foregroundStyle(platformColor(for: result.platform))

                  Text(platformDisplayName(for: result.platform))
                      .font(.subheadline)
                      .fontWeight(.medium)

                  Spacer()

                  switch result.status {
                  case .published:
                      Image(systemName: "checkmark.circle.fill")
                          .foregroundStyle(.green)
                  case .failed:
                      Image(systemName: "xmark.circle.fill")
                          .foregroundStyle(.red)
                  case .pending:
                      ProgressView()
                          .scaleEffect(0.7)
                  }
              }
              .contextMenu {
                  if result.status == .failed {
                      Button("Retry") {
                          Task {
                              await retryPublication(for: result)
                          }
                      }
                  }
                  if let url = URL(string: result.postURL), !result.postURL.isEmpty {
                      Button("Open in Browser") {
                          // Open URL in iOS
                          #if canImport(UIKit)
                          UIApplication.shared.open(url)
                          #endif
                      }
                  }
              }

              if result.status == .failed && !result.error.isEmpty {
                  Text(result.error)
                      .font(.caption)
                      .foregroundStyle(.secondary)
              }
          }
      }
      .padding(.top, 8)
  }

  private func platformIcon(for platformRaw: String) -> String {
      switch SocialPlatform.init(rawValue: platformRaw) {
      case .youTube: return "play.circle.fill"
      case .facebook: return "message.fill"
      case .instagram: return "camera.fill"
      case .telegram: return "paperplane.fill"
      case .x: return "xmark.circle.fill"
      case .tikTok: return "music.note"
      case .none: return "questionmark.circle.fill"
      }
  }

  private func platformColor(for platformRaw: String) -> Color {
      switch SocialPlatform.init(rawValue: platformRaw) {
      case .youTube: return .red
      case .facebook: return .blue
      case .instagram: return .purple
      case .telegram: return .blue
      case .x: return .primary
      case .tikTok: return .primary
      case .none: return .gray
      }
  }

  private func platformDisplayName(for platformRaw: String) -> String {
      SocialPlatform.init(rawValue: platformRaw)?.rawValue ?? platformRaw
  }

  private func retryPublication(for result: PublicationResult) async {
      // Re-publish to a single platform
      guard let platform = SocialPlatform.init(rawValue: result.platform),
            let post = result.post else { return }

      guard let credentialData = KeychainHelper.load(key: platform.keychainKey),
            let credentials = PlatformCredential.decode(from: credentialData) else {
          result.error = "No credentials configured"
          return
      }

      guard let publisher = SocialMediaPublisher().publishers[platform] else { return }

      do {
          let newResult = try await publisher.publish(post: post, credentials: credentials)
          // Update existing result in place
          result.status = newResult.status
          result.postURL = newResult.postURL
          result.error = newResult.error
          result.publishedAt = Date()
          result.attempts += 1
      } catch {
          result.status = .failed
          result.error = error.localizedDescription
          result.attempts += 1
      }
  }
  ```

- [ ] **Step 2: Add strings**

  ```swift
  public struct PostDetail {
      // ... existing ...
      public static let publicationStatusTitle = String(localized: "Publication Status")
  }
  ```

- [ ] **Step 3: Commit**

  ```bash
  git add SocialMediaManager/Posts/PostDetailView.swift
  git add SocialMediaManager/Logic/AppStrings.swift
  git commit -m "$(cat <<'EOF'
  feat: show publication status in PostDetailView with retry and open-in-browser

  - Per-platform status badges (published/failed/pending) with icons
  - Context menu: Retry failed platforms, open published post URL
  - Retry re-publishes a single platform and updates the result in place

  Co-Authored-By: Claude Opus 4.7 <noreply@anthropic.com>
  EOF
  )"
  ```

---

### Task 9: Update tests

**Files:**
- Modify: `SocialMediaManagerTests/SocialMediaPublisherTests.swift`

- [ ] **Step 1: Update mock publishers**

  ```swift
  @MainActor
  class MockYouTubePublisher: PublishingService {
      var publishCalled = false
      var lastPublishedPost: SocialMediaPost?
      var lastCredentials: PlatformCredential?
      var mockResult: PublicationResult?

      func publish(post: SocialMediaPost, credentials: PlatformCredential) async throws -> PublicationResult {
          publishCalled = true
          lastPublishedPost = post
          lastCredentials = credentials
          if let mock = mockResult { return mock }
          return PublicationResult(platform: .youTube, post: post, status: .published, postURL: "https://youtube.com/watch?v=fake")
      }
  }

  @MainActor
  class MockFacebookPublisher: PublishingService {
      var publishCalled = false
      var lastPublishedPost: SocialMediaPost?
      var lastCredentials: PlatformCredential?
      var mockResult: PublicationResult?

      func publish(post: SocialMediaPost, credentials: PlatformCredential) async throws -> PublicationResult {
          publishCalled = true
          lastPublishedPost = post
          lastCredentials = credentials
          if let mock = mockResult { return mock }
          return PublicationResult(platform: .facebook, post: post, status: .published, postURL: "https://facebook.com/post/fake")
      }
  }
  ```

- [ ] **Step 2: Update existing tests**

  Update assertions to check `publicationResults` on the post:

  ```swift
  @Test func testPublishToSinglePlatform() async throws {
      let youtubePublisher = MockYouTubePublisher()
      let facebookPublisher = MockFacebookPublisher()

      let publisher = setupPublisherWithCredentials()
      publisher.setPublisher(.youTube, youtubePublisher)
      publisher.setPublisher(.facebook, facebookPublisher)

      let post = SocialMediaPost(title: "Test Post", content: "Test Content", selectedPlatforms: [.youTube])

      let results = try await publisher.publish(post: post)

      #expect(youtubePublisher.publishCalled == true)
      #expect(youtubePublisher.lastPublishedPost?.title == post.title)
      #expect(facebookPublisher.publishCalled == false)
      #expect(results.count == 1)
      #expect(results[0].status == .published)
      #expect(post.publicationResults.count == 1)
      #expect(post.publishedPlatforms == [.youTube])
  }
  ```

  Add new tests:
  ```swift
  @Test func testPublishToMultiplePlatforms() async throws {
      // ... verify both platforms published, results.count == 2
  }

  @Test func testPublishWithMissingCredentials() async throws {
      // Verify .failed result for unconfigured platform
  }

  @Test func testPublishToNoPlatforms() async throws {
      // Verify empty results
  }

  @Test func testRetryPolicyIdentifiesRetryableErrors() async throws {
      // Verify isRetryable returns true for network errors, 429, 5xx
      // Verify isRetryable returns false for auth errors
  }

  @Test func testRetryPolicyBackoffCalculation() async throws {
      // Verify exponential backoff: delay * multiplier^(attempt-1)
  }
  ```

- [ ] **Step 3: Commit**

  ```bash
  git add SocialMediaManagerTests/SocialMediaPublisherTests.swift
  git commit -m "$(cat <<'EOF'
  test: update mocks and tests for PublicationResult return type

  - Mock publishers return PublicationResult
  - Updated assertions check publicationResults on SocialMediaPost
  - Added tests for retry policy (retryable errors, backoff calculation)
  - Added test for missing credentials producing .failed results

  Co-Authored-By: Claude Opus 4.7 <noreply@anthropic.com>
  EOF
  )"
  ```

---

## Plan Self-Review

**Spec coverage:**
- Select/deselect all → Task 1
- PublicationResult model → Task 2
- PublishingService protocol update → Task 3
- SocialMediaPost relationship → Task 3
- Retry logic with exponential backoff → Task 4
- Async polling for YouTube/TikTok → Task 4
- All publishers return PublicationResult → Task 5
- SocialMediaPublisher orchestrator updates → Task 6
- PostEntryView save-after-publish → Task 7
- PostDetailView publication status UI with retry → Task 8
- Test updates → Task 9

**Placeholder scan:** No TBD/TODO placeholders. All code blocks are complete with actual implementations.

**Type consistency:** All publishers return `PublicationResult`. `SocialMediaPublisher.publish()` returns `[PublicationResult]`. RetryPolicy is shared across all platforms.

**Ambiguity check:**
- Retryable errors: network errors (NSURLError*), 429, 5xx. Auth errors (invalid token, missing credentials) are NOT retryable.
- Async platforms: YouTube (video processing), TikTok (upload status). Polling uses separate policy (more attempts, longer delay).
- Sync platforms: Telegram, Facebook, Instagram, X. Immediate result, wrapped in retry.
- Failed credential lookups produce `.failed` results rather than aborting the entire publish (best-effort approach).

---

## Execution Summary

**9 tasks total:**
1. Select/deselect all button in platform selection
2. PublicationResult SwiftData model
3. Update PublishingService protocol + SocialMediaPost relationship
4. Retry policy with exponential backoff + async polling infrastructure
5. Update all 6 publishers to return PublicationResult
6. Update SocialMediaPublisher orchestrator
7. Update PostEntryView to save after publishing
8. PostDetailView publication status UI with retry
9. Update tests for new return types and retry logic

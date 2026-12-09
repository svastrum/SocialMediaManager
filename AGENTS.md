# AGENTS.md — SocialMediaManager

Single source of truth for AI coding agents (and humans). `CLAUDE.md` imports this file.
Content verified against `main` on 2026-12-09 — if you find drift, fix the doc.

## What this is

SocialMediaManager — a SwiftUI **multiplatform** app (iOS/iPadOS + macOS 26+, arm64) for
creating, managing, and publishing social media posts across six platforms (Facebook,
Instagram, X, YouTube, TikTok, Telegram). SwiftData persistence, file-backed media,
Keychain-stored credentials. **No external dependencies** (no SPM packages, CocoaPods, Carthage).

## Commands

- Build/run: Xcode — open `SocialMediaManager.xcodeproj`, scheme `SocialMediaManager`, Cmd+R.
- Full unit gate (iPhone): `xcodebuild test -scheme SocialMediaManager -destination 'platform=iOS Simulator,id=58D35A7C-9456-4C9A-94D0-EF40EDA747BB'` (iPhone 17 Pro Test, iOS 26.5).
- iPad UI gate: same destination id `506BEC3B-40A8-469D-B242-AE88A11DFC75` (iPad Pro 13-inch M5) with `-only-testing:SocialMediaManagerUITests`.
- Single test: add `-only-testing:SocialMediaManagerTests/MyTests` (unit) or `-only-testing:SocialMediaManagerUITests/MyUITests/testName` (UI).
- **Never run two xcodebuild invocations in parallel.**
- macOS packaging check: `scripts/build-mac.sh [beta|release]` (the seam for the parked DMG increment).

## Workflow discipline

- **TDD is mandatory for behavior changes**: failing test first, witness RED, implement, witness GREEN.
- An increment ships as: branch → TDD → commit → full gate on **both** destinations → PR →
  **explicit user merge approval** (agents never self-merge) → cleanup (sync main, delete branch;
  never delete a stacked PR's base branch).
- Design docs and plans: `docs/superpowers/specs|plans/` (tracked). Agent scratch/ledgers:
  `.superpowers/` (gitignored — never commit it).
- Outstanding items: `docs/ROADMAP.md`. Everything the user must do personally: `docs/USER-ACTIONS.md`.

## Architecture (current)

- Entry: `SocialMediaManagerApp.swift` (`@main`) wires the SwiftData container in `Logic/DataContainer.swift`.
- Models: `SocialMediaPost` (title/content/media/platforms/`isDraft`/timestamp), `MediaItem`.
  **Media is file-backed**: `Logic/MediaStore.swift` keeps images/videos under Application Support;
  models store filenames, publishers stream from disk; `MediaOrphanSweeper` runs at launch.
  `MediaFacts` extracts dimensions/duration; `YouTubeClassification` derives Short/regular hints.
- Publishing: `Logic/Publishers/` — `PublishingService` protocol; **all six platforms implemented**
  (Facebook Graph API; Instagram with S3 media hosting via the `MediaHost` seam + `S3SigV4`;
  YouTube resumable upload; X; TikTok; Telegram Bot API) plus `RetryPolicy` and
  `MultipartBodyBuilder`. `Logic/SocialMediaPublisher.swift` orchestrates and supports
  `setPublisher(_:for:)` dependency injection.
- YouTube auth: `Logic/GoogleOAuthCoordinator.swift` — system-browser PKCE; canonical scopes
  `youtube.upload` + `youtube.readonly` (no hyphen; verified against Google's discovery doc).
- Platform rules: `Models/SocialPlatform.swift` — per-platform `characterLimit` and
  `PlatformPublishCapabilities` (`maxVideoSeconds`, `maxMediaBytes`) enforced before publishing.
- Security: `Logic/KeychainHelper.swift` — `kSecClassGenericPassword`, keys like `apiKey_YouTube`,
  `AfterFirstUnlockThisDeviceOnly`. **Real credentials never enter the repo**; tests use obvious fakes.
- UI: `Posts/` — `PostsView` (hexagon tiles; standard labeled rows at ≥ `.accessibility3` Dynamic
  Type), `PostEntryView` (compose: `MarkdownEditor` + formatting toolbar, media picker),
  `PostDetailView`; `CustomViews/` — `HexagonView`/`HexagonLayout`, `SettingsView`, `PlatformHelpView`.
- Multiplatform: UIKit-dependent code lives behind `#if canImport(UIKit)` via a `PlatformImage`
  bridge; macOS uses SwiftUI fallbacks (e.g. `TextEditor`). Keep the macOS build green.
- Localization: **all** user-facing strings in `Logic/AppStrings.swift` via `String(localized:)`.
  (No xcstrings symbol keys — despite what generic Swift guides may say.)
- Accessibility: VoiceOver names/traits on every control, 44pt minimum targets, WCAG-checked
  contrast (`Logic/ContrastRatio.swift` + `BrandPalette`), Reduce Motion/Transparency branches.

## Swift style rules

- Swift 6 with strict concurrency — assume strict rules. Modern async/await only: never
  `DispatchQueue.main.async`, never `Task.sleep(nanoseconds:)`.
- `@Observable` classes marked `@MainActor`; prefer `@Observable`/`@State`/`@Bindable` over
  `ObservableObject`/`@Published`/`@StateObject` unless integrating legacy code.
- Modern Foundation/FormatStyle over legacy: `myDate.formatted(date:time:)` not `DateFormatter`;
  `URL.appending(path:)`; `replacing(with:)`; `localizedStandardContains()` for user-input filtering.
- SwiftUI: `foregroundStyle()` not `foregroundColor()`; `clipShape(.rect(cornerRadius:))`;
  `NavigationStack` + `navigationDestination(for:)`; two-parameter (or no) `onChange`; `Button`
  over `onTapGesture` for actions; Dynamic Type over forced font sizes; static member lookup
  (`.circle`, `.borderedProminent`); `bold()` over `fontWeight(.bold)`.
- Target iOS 26.0+. HIG and App Review guidelines are hard requirements (Dark Mode, Dynamic Type,
  VoiceOver, 44pt targets).
- Avoid force unwraps and force `try` unless genuinely unrecoverable. Avoid `AnyView` unless required.
- No third-party dependencies without asking first. No secrets in the repository.
- Favor one type per file; break large views into `View` structs (private helper methods and
  small computed properties are fine — the codebase uses both).
- Unit-test core logic; UI tests only for flows, hit-testing, and a11y sweeps unit tests can't reach.

## Testing notes & known pitfalls

- Swift Testing (`@Test`/`#expect`) and XCTest coexist; UI tests are XCTest.
- UI classes: `PlatformSetupUITests` (Settings/compose flows), `PublishVisibilityUITests`,
  `iPadPolishUITests` (regular-width only — `XCTSkipIf` guards), launch tests.
- The Settings form **virtualizes rows** — scroll-until-exists before touching a field; field
  `accessibilityLabel`s equal their placeholders, so subscript queries resolve either way.
- Hexagon tiles are synthetic a11y elements XCUITest reports "not hittable" — coordinate-tap the
  largest label match (existing tests show the pattern).
- Container a11y modifiers (`.combine`/`.ignore`/`accessibilityHidden`) do NOT reliably remove child
  Texts from XCUITest's tree — use ONE concatenated `Text` per logical element instead.
- xcodebuild logs burst-flush (pass counts sit static mid-run — check process liveness + log mtime);
  `xcresulttool` output is semi-readable encoded text — grep it, don't JSON-parse it.
- Judge gates by exit code + `TEST SUCCEEDED`; investigate every failed test. Known parallel-load
  flakes get the isolated-rerun protocol (class rerun, then full rerun) before declaring a regression.

## Docs map

`README.md` (human overview) · `docs/ROADMAP.md` (program state) · `docs/USER-ACTIONS.md`
(user-side checklist) · `docs/appstore/submission-prep.md` (submission worksheet) ·
`Configuration.md` (per-platform credential setup) · `docs/site/` (live privacy/support Pages site) ·
`Privacy.md` / `LICENSE`.
# SocialMediaManager

A SwiftUI multiplatform app (iOS · iPadOS · macOS) for creating, managing, and publishing
social media posts across six platforms — Facebook, Instagram, X, YouTube, TikTok, and
Telegram — from one place.

## Features

- **One composer, six destinations** — title, content with a formatting toolbar (Bold /
  Italic / List / Link) and system Writing Tools support, photos & videos, and per-post
  platform selection.
- **Real platform integrations** — YouTube OAuth 2.0 (system-browser PKCE, resumable
  uploads), Instagram with optional S3-compatible media hosting (SigV4-signed), Facebook
  Graph API, Telegram Bot API, plus X and TikTok.
- **Per-platform rule enforcement** — character limits and media ceilings (e.g. YouTube's
  12 h / 256 GB) are validated before publishing, with clear warnings.
- **Drafts** — save without publishing, edit & publish in place, draft badges throughout.
- **File-backed media** — attachments live as files under Application Support; publishers
  stream from disk, keeping memory stable for long videos.
- **Secure credentials** — API keys and tokens live in the platform Keychain, never in the
  repository or cloud storage.
- **Accessibility-first** — VoiceOver support throughout, 44pt touch targets, WCAG-checked
  contrast, Dynamic Type (large-text list layout), and Reduce Motion/Transparency support.
- **Private by design** — no analytics, no tracking. See the
  [privacy policy](docs/site/privacy.html).

## Requirements

- Xcode 26 or later
- iOS 26.0+ (simulator or device) · macOS 26+ (Apple silicon)
- Swift 6 toolchain — **no third-party dependencies**

## Build & test

Open `SocialMediaManager.xcodeproj` (scheme `SocialMediaManager`) and press Cmd+R, or run
the suites from the terminal:

```bash
# Unit + UI suite on an iPhone simulator destination
xcodebuild test -scheme SocialMediaManager \
  -destination 'platform=iOS Simulator,name=<your iPhone simulator>'

# iPad UI suite (regular-width split-view tests)
xcodebuild test -scheme SocialMediaManager \
  -destination 'platform=iOS Simulator,name=<your iPad simulator>' \
  -only-testing:SocialMediaManagerUITests
```

`AGENTS.md` lists the exact gate destinations and the full contributor/agent workflow.

## Setting up platform credentials

Each platform needs its own API credentials. Step-by-step instructions for all six are in
[`Configuration.md`](Configuration.md); keys are entered in the app's Settings screen and
stored in the Keychain.

## Documentation

- [`AGENTS.md`](AGENTS.md) — architecture, conventions, style rules, testing notes
- [`docs/ROADMAP.md`](docs/ROADMAP.md) — program state and outstanding items
- [`docs/appstore/submission-prep.md`](docs/appstore/submission-prep.md) — App Store submission worksheet
- [`docs/site/privacy.html`](docs/site/privacy.html) · [`docs/site/support.html`](docs/site/support.html) — policy & support pages (published via GitHub Pages)

## License

Apache License 2.0 — see [LICENSE](LICENSE).
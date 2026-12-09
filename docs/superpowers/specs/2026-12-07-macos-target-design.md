# Native macOS target — design spec

**Date:** 2026-12-07
**Context:** App Store prep program, increment 4 of `docs/ROADMAP.md`. User decisions on record:
macOS distributes via **GitHub Releases (Developer ID + DMG), NOT the Mac App Store** (rules out
"Designed for iPad"); approach = **SwiftUI native multiplatform** (rules out Catalyst);
**macOS 26/27+ only** (no older-macOS support) and **Apple Silicon (arm64) only** (no Intel);
Mac packages are built by a **side script decoupled from the iOS/iPad App Store release**
(beta or release flavors).

## Context

The app is SwiftUI-first with minimal UIKit surface. Audited 2026-12-07:

- `UIApplication.shared.open(url)` — `Posts/PostDetailView.swift:259` (permalink button).
- `UIApplication.shared.connectedScenes` — `Logic/GoogleOAuthCoordinator.swift:336`
  (KeyWindowPresentationContext for ASWebAuthenticationSession).
- `import PhotosUI` (PhotosPicker) — `PostEntryView.swift`, `PostEntryViewModel.swift`:
  **portable** — Apple documents PhotosPicker on macOS 13+ ([docs](https://developer.apple.com/documentation/photosui/photospicker)).
- A broader grep flags `PostEntryViewModel`, `HexagonView` for UIKit-family symbols
  (UIImage/AVPlayer-class) — per-file audit during implementation; `#canImport(UIKit)` is the
  established guard pattern.
- Target settings: `IPHONEOS_DEPLOYMENT_TARGET = 26.0` (tests 26.1), `SUPPORTS_MACCATALYST = NO`,
  `TARGETED_DEVICE_FAMILY = "1,2"`; project uses PBXFileSystemSynchronizedRootGroup (new files
  auto-bundle).
- System frameworks used are all native-macOS: SwiftData (14+), Security/Keychain, AVFoundation,
  AuthenticationServices (10.15+), os Logger.

## Goals

1. The existing app target builds and runs as a **native macOS 26+ app, arm64 only**, from the same
   SwiftUI codebase.
2. Platform-specific code confined to `#if os(...)` guards; zero iOS behavior change.
3. A launched-and-screenshotted Mac build as the verification record (this machine is a real Mac —
   GUI verification is possible without a simulator).
4. **`scripts/build-mac.sh`** — a side script producing a Mac `.app` package with **beta/release
   flavors**, fully decoupled from the iOS App Store release flow. Increment 5 layers
   Developer ID signing + notarization + DMG + GitHub Releases on top of this script; it is NOT
   built here.

## Non-goals

- Mac App Store distribution, sandboxing, entitlements (Developer ID direct distribution needs
  neither; hardened runtime/notarization land in increment 5).
- Intel (x86_64) Mac support and macOS versions below 26 (user decision — arm64/current-gen only).
- Notarization, DMG creation, and the GitHub Releases upload workflow (increment 5).
- Sparkle or any update mechanism; `.fileImporter`/Files-based media import (PhotosPicker suffices
  for v1); hover/pointer polish; custom `.commands` menus; a Mac UI-test suite (build + launch
  smoke instead — recorded marker).
- Lowering the iOS deployment target.

## Design

### 1. Target & deployment

Add macOS as a destination of the existing app target (no new target, no Catalyst). **macOS
deployment floor: 26.0** (user decision: macOS 26/27+ only) — paired with the iOS 26.0 target, so
the SDK generation matches and iOS-26-era API dependencies are covered by construction (the old
14.0-floor compile risk is gone). **Architecture: arm64 only** (user decision; `ARCHS`/destination
`arch=arm64`, no Intel slice). The iOS target stays at 26.0.

Mechanism risk (open item 2): the project is edited headlessly (no Xcode GUI). Adding a destination
means pbxproj build-setting surgery (per-platform deployment targets / supported platforms). If the
single-target destination model resists headless editing, the sanctioned fallback is a **second
target sharing the same synchronized-source folder** (iOS app + macOS app), recording the deviation.

### 2. Platform deltas

- `PostDetailView` external link: `#if os(macOS) NSWorkspace.shared.open(url) #else
  UIApplication.shared.open(url) #endif` (or a tiny `PlatformOps.openURL(_:)` helper — implementer's
  choice, one call site today).
- `GoogleOAuthCoordinator.KeyWindowPresentationContext`: `#if os(macOS)` branch using
  `NSApplication.shared.keyWindow`/`windows` for the `ASWebAuthenticationSession` presentation
  anchor; iOS branch unchanged.
- Full UIKit-surface audit during implementation (grep `UIApplication|UIImage|UIColor|UIKit`),
  each hit guarded or ported; `#canImport(UIKit)` remains the pattern.
- PhotosPicker, sheets, hexagons, MediaStore (Application Support paths), Keychain, SwiftData,
  networking: no changes expected — verify by running, not by speculating.

### 3. Mac UX baseline

Native windowing, default menus (Edit/copy-paste automatic), and the existing ⌘N/⌘, shortcuts work
through SwiftUI's Mac bindings. Sheets present as window-attached sheets — acceptable for v1.
Toolbar buttons remain the entry points; no custom command menus (YAGNI).

### 4. Build script & verification

**`scripts/build-mac.sh [beta|release]`** (default flavor: `beta`): builds the macOS target for
arm64 via `xcodebuild`, stages the product under `build/macos/<flavor>/` (e.g.
`SocialMediaManager.app`), and prints the product path. Version stamping stays whatever the project
already declares; flavor distinction is directory-level (and, if cheap, a display-name suffix —
implementer's call, recorded). The script is the seam increment 5 extends with signing/notarization/
DMG — keep signing out of it (adhoc/default local signing only) so the decoupling holds.

Verification:

1. `scripts/build-mac.sh beta` → BUILD SUCCEEDED and a launchable .app produced (this exercises
   `xcodebuild build -destination 'platform=macOS,arch=arm64'` under the hood).
2. Launch the built .app on this machine (`open` the product), exercise: window renders (hexagon
   grid or empty state), Settings opens, a post can be created (no publish attempted), detail
   column works. `screencapture` the window(s) as the visual record (if macOS prompts for Screen
   Recording permission for the terminal, record it and verify via the launch log + screenshot if
   granted).
3. iPhone + iPad UI suites and the unit suite: green, unchanged (iOS-destination commands as in
   increment 3).
4. OAuth consent flow on Mac: NOT verifiable headlessly without a Google account — recorded as a
   manual marker (the macOS presentation-anchor branch is new code).

### 5. Error handling

Platform branches are compile-time (`#if os`), so no runtime fallbacks. A macOS build failure of an
unaudited UIKit symbol is caught at step 1 (compile), not at runtime.

## Decisions log

1. **2026-12-07 — SwiftUI native multiplatform over Catalyst** (user decision). *Why:* native Mac
   UX, one codebase, Apple's direction; audit showed a tiny UIKit surface. *Cost if wrong:* more
   upfront platform-delta work than Catalyst.
2. **2026-12-07 — macOS floor 26.0, arm64 only** (user decision, superseding the earlier 14.0
   proposal). *Why:* focus on current-generation macOS (26/27+) and Apple Silicon; paired SDK
   generation with the iOS 26.0 target removes the older-floor compile risk entirely. *Cost if
   wrong:* pre-26 / Intel Macs excluded — explicitly unwanted.
3. **2026-12-07 — No sandbox/entitlements.** *Why:* Developer ID direct distribution doesn't
   require them; MAS would (not our channel). *Cost if wrong:* none for this channel.
4. **2026-12-07 — Build+launch+screenshot verification, no Mac UI-test suite.** *Why:* XCUITest on
   macOS is slow/flaky headless and the surface is small; increment 5's notarization run will
   exercise the binary further. *Cost if wrong:* Mac regressions slip past CI until manual runs.
5. **2026-12-07 — Side build script, decoupled from App Store releases** (user decision). *Why:*
   Mac beta/release packages can ship on their own cadence via GitHub Releases; the script is the
   seam increment 5 extends (signing/notarization/DMG) without touching the iOS flow. *Cost if
   wrong:* script needs rework if flavors later need separate bundle IDs (unlikely — Mac channel
   is direct-distribution only).

## Open items / to verify at implementation

1. Headless pbxproj destination editing vs the second-target fallback (mechanism risk §1).
2. PhotosPicker actually opening a usable picker on macOS 26 at runtime (docs say available;
   verify in the launch smoke).
3. `screencapture` permissions on this machine for the visual record.
4. The macOS `KeyWindowPresentationContext` branch compiles and presents (runtime verification
   needs a real Google account — manual marker).

## References

- `docs/ROADMAP.md` (increment 4 of the App Store prep program; increment 5 = DMG/notarization)
- Increment 3: `docs/superpowers/specs/2026-12-07-ipad-polish-design.md` (PR #12)
- PhotosPicker availability: https://developer.apple.com/documentation/photosui/photospicker
- Existing code: `SocialMediaManagerApp.swift`, `Posts/PostDetailView.swift`,
  `Logic/GoogleOAuthCoordinator.swift`, `CustomViews/HexagonView.swift`
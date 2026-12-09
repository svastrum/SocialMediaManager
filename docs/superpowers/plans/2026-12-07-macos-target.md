# Native macOS target Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Build and run the existing SwiftUI app as a native macOS 26+ (arm64-only) application from the same codebase, plus a decoupled `scripts/build-mac.sh` producing beta/release `.app` packages for increment 5's DMG/notarization work.

**Architecture:** The app target already declares `SUPPORTED_PLATFORMS = "iphoneos iphonesimulator macosx"`; the work is (a) the macOS deployment target setting, (b) six audited UIKit call sites ported behind `#if canImport(UIKit)`/`#else` with a shared image typealias helper, (c) a build script as the packaging seam. iOS behavior is gated by the existing suites, unchanged.

**Tech Stack:** Swift 6 (strict concurrency), SwiftUI, xcodebuild multi-destination builds, pbxproj editing (headless — no Xcode GUI), AppKit bridges (NSWorkspace/NSApplication/NSImage), Swift Testing / XCTest (iOS-side regression only).

**Spec:** `docs/superpowers/specs/2026-12-07-macos-target-design.md`

**Execution order:** 1 → 2 → 3.

## Global Constraints

- macOS 26.0 floor, arm64 ONLY (user decisions — no Intel, no older macOS).
- Zero iOS behavior change: iPhone + iPad UI suites and the unit suite stay green UNCHANGED; iOS rendering code paths must remain byte-equivalent (`#if canImport(UIKit)` branches keep the existing UIImage code verbatim).
- No new dependencies; no Catalyst; no sandbox/entitlements; no signing changes (local automatic signing only — increment 5 adds Developer ID).
- No Mac UI-test suite (spec non-goal); verification = macOS build + launched-app smoke + `screencapture`.
- xcodebuild: never two concurrent processes; on simulator/service errors unrelated to changes, wait 90s and retry once. iOS dest = id=58D35A7C-9456-4C9A-94D0-EF40EDA747BB; iPad dest = id=506BEC3B-40A8-469D-B242-AE88A11DFC75; macOS dest = `'platform=macOS,arch=arm64'`.
- Commit trailer: `Co-Authored-By: Claude Code <noreply@anthropic.com>`; PR body ends with `🤖 Generated with [Claude Code](https://claude.com/claude-code)`.
- Never stage the two pre-existing unstaged deletions (`.claude/settings.json`, the 2026-05-11 txt).
- User pre-approved autonomous PR merge on green tests (standing, 2026-12-06) — report the merge.

## Audited platform-delta inventory (grep 2026-12-07)

| Site | Symbol | Port |
|---|---|---|
| `Posts/PostDetailView.swift:259` | `UIApplication.shared.open(url)` | `NSWorkspace.shared.open(url)` under `#if os(macOS)` |
| `Logic/GoogleOAuthCoordinator.swift:336` | `UIApplication.shared.connectedScenes` (KeyWindowPresentationContext) | `NSApplication.shared` key/visible window under `#else` (ASPresentationAnchor == NSWindow on macOS) |
| `CustomViews/HexagonView.swift:21-23` | `UIImage(contentsOfFile:)` (backgroundImage) | shared platform-image helper (below) |
| `Posts/PostEntryView.swift:339-351` | `UIImage(contentsOfFile:)` (StoredMediaImage) | shared helper |
| `Posts/PostEntryView.swift:359-374` | `UIImage(cgImage:)` (VideoThumbnailView) | shared helper |
| (sweep) | any residual `UIImage`/`UIApplication`/`UIColor`/`import UIKit` in `SocialMediaManager/` | guard or port each; `#canImport(UIKit)` is the established pattern |

Shared helper (create `SocialMediaManager/CustomViews/PlatformImage.swift`):

```swift
//
//  PlatformImage.swift
//  SocialMediaManager
//
//  Created by D on 2026-12-07.
//
//  Minimal UIKit/AppKit image bridge so media views compile on both platforms
//  without changing iOS behavior.
//

#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

#if canImport(UIKit)
typealias PlatformImage = UIImage
#else
typealias PlatformImage = NSImage
#endif

enum PlatformImageLoader {
    static func contentsOfFile(_ path: String) -> PlatformImage? {
        #if canImport(UIKit)
        return UIImage(contentsOfFile: path)
        #else
        return NSImage(contentsOfFile: path)
        #endif
    }

    static func cgImage(_ cgImage: CGImage) -> PlatformImage? {
        #if canImport(UIKit)
        return UIImage(cgImage: cgImage)
        #else
        return NSImage(cgImage: cgImage, size: .zero)
        #endif
    }
}
```

View-side rendering (`Image(uiImage:)` / `Image(nsImage:)`) needs a small conditional too — implementer adds either a tiny `PlatformImageView(_ image: PlatformImage?, contentMode...)` helper or inline `#if` at each of the three sites; iOS branch must render exactly as today (suites are the gate).

---

### Task 1: macOS build enablement + platform deltas

**Files:**
- Modify: `SocialMediaManager.xcodeproj/project.pbxproj` (macOS deployment target only — `SUPPORTED_PLATFORMS` already lists `macosx`)
- Create: `SocialMediaManager/CustomViews/PlatformImage.swift`
- Modify: `SocialMediaManager/Posts/PostDetailView.swift`, `SocialMediaManager/Logic/GoogleOAuthCoordinator.swift`, `SocialMediaManager/CustomViews/HexagonView.swift`, `SocialMediaManager/Posts/PostEntryView.swift` (+ any sweep hits)

**Interfaces:**
- Consumes: nothing prior.
- Produces: `platform=macOS,arch=arm64` BUILD SUCCEEDED; `PlatformImage`/`PlatformImageLoader` used by the three image sites; iOS paths untouched.

- [ ] **Step 1: Baseline probe (RED record)**

Run: `xcodebuild build -scheme SocialMediaManager -destination 'platform=macOS,arch=arm64' -derivedDataPath build/DerivedData-mac 2>&1 | grep -E "error:|BUILD" | head -30`
Expected: failure(s) — record them (likely: missing MACOSX_DEPLOYMENT_TARGET and/or UIKit symbol errors). This is the RED baseline.

- [ ] **Step 2: pbxproj — macOS deployment target**

In the APP target's Debug and Release build configuration blocks (the ones containing `IPHONEOS_DEPLOYMENT_TARGET = 26.0` and `SUPPORTED_PLATFORMS = "iphoneos iphonesimulator macosx"`, ~lines 444–461), add if absent:

```
				MACOSX_DEPLOYMENT_TARGET = 26.0;
```

Do NOT touch the test targets' configurations. If a later macOS build error implicates `TARGETED_DEVICE_FAMILY` or signing on macOS, make the minimal per-platform adjustment and record it (do not change iOS values).

- [ ] **Step 3: Platform deltas**

Apply the audited inventory table above. Rules:
- iOS branches keep EXISTING code verbatim (suites gate behavior); macOS branches are new.
- Create `PlatformImage.swift` exactly as sketched (or equivalent if the compiler demands tweaks — record).
- `PostDetailView` external link and `GoogleOAuthCoordinator` anchor: `#if os(macOS)` … `#else` (existing iOS code) … `#endif`. For the macOS anchor (presentationAnchor returns `ASPresentationAnchor`, which is `NSWindow` on macOS):

```swift
        // macOS branch of KeyWindowPresentationContext.presentationAnchor(for:)
        NSApplication.shared.keyWindow
            ?? NSApplication.shared.windows.first(where: { $0.isVisible })
            ?? ASPresentationAnchor()
```

(The windowless fallback matches the accepted residual from the YouTube program's review.)
- Run the sweep grep (`UIApplication|UIImage|UIColor|import UIKit` over `SocialMediaManager/`) and port/guard every remaining hit.

- [ ] **Step 4: Iterate to green**

Re-run Step 1's build command until `** BUILD SUCCEEDED **`. Then verify architecture (Step 1's
probe builds Debug — search both configurations):
`file "$(find build/DerivedData-mac/Build/Products -name 'SocialMediaManager.app' | head -1)/Contents/MacOS/SocialMediaManager"` → expect `arm64`.

- [ ] **Step 5: iOS regression (unchanged behavior gate)**

Run the unit suite (iPhone dest) and both UI suites:
```
xcodebuild test -scheme SocialMediaManager -destination 'platform=iOS Simulator,id=58D35A7C-9456-4C9A-94D0-EF40EDA747BB' -only-testing:SocialMediaManagerTests
xcodebuild test -scheme SocialMediaManager -destination 'platform=iOS Simulator,id=58D35A7C-9456-4C9A-94D0-EF40EDA747BB' -only-testing:SocialMediaManagerUITests/PlatformSetupUITests
xcodebuild test -scheme SocialMediaManager -destination 'platform=iOS Simulator,id=506BEC3B-40A8-469D-B242-AE88A11DFC75' -only-testing:SocialMediaManagerUITests/iPadPolishUITests
```
All green (0 failures; iPhone log-grep counts run ~213+/4 skipped).

- [ ] **Step 6: Commit**

```bash
git add SocialMediaManager.xcodeproj/project.pbxproj SocialMediaManager/CustomViews/PlatformImage.swift SocialMediaManager/Posts/PostDetailView.swift SocialMediaManager/Logic/GoogleOAuthCoordinator.swift SocialMediaManager/CustomViews/HexagonView.swift SocialMediaManager/Posts/PostEntryView.swift
git commit -m "Enable native macOS build with platform-conditional UIKit deltas

Co-Authored-By: Claude Code <noreply@anthropic.com>"
```

(Add any sweep-hit files to the `git add` list.)

---

### Task 2: build script + launch smoke

**Files:**
- Create: `scripts/build-mac.sh`
- Possibly Modify: any file if the launch smoke exposes a runtime platform issue (record each)

**Interfaces:**
- Consumes: Task 1's building macOS target.
- Produces: `scripts/build-mac.sh [beta|release]` → stages `build/macos/<flavor>/SocialMediaManager.app`; the verification record (screenshots) for the PR.

- [ ] **Step 1: Write the script**

Create `scripts/build-mac.sh` (chmod +x):

```bash
#!/bin/bash
# Build the macOS app package. Flavor: beta (default) or release.
# Increment 5 layers signing/notarization/DMG on top of this script.
set -euo pipefail

FLAVOR="${1:-beta}"
if [[ "$FLAVOR" != "beta" && "$FLAVOR" != "release" ]]; then
  echo "usage: $0 [beta|release]" >&2
  exit 2
fi

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DERIVED="$REPO_ROOT/build/DerivedData-mac"
STAGE="$REPO_ROOT/build/macos/$FLAVOR"

xcodebuild build \
  -scheme SocialMediaManager \
  -project "$REPO_ROOT/SocialMediaManager.xcodeproj" \
  -configuration Release \
  -destination 'platform=macOS,arch=arm64' \
  -derivedDataPath "$DERIVED" \
  -quiet

APP_PATH="$(find "$DERIVED/Build/Products/Release" -maxdepth 1 -name 'SocialMediaManager.app' | head -1)"
if [[ -z "$APP_PATH" ]]; then
  echo "error: SocialMediaManager.app not found in $DERIVED/Build/Products/Release" >&2
  exit 1
fi

rm -rf "$STAGE"
mkdir -p "$STAGE"
cp -R "$APP_PATH" "$STAGE/"

ARCH_INFO="$(file "$STAGE/SocialMediaManager.app/Contents/MacOS/SocialMediaManager")"
echo "built ($FLAVOR): $STAGE/SocialMediaManager.app"
echo "arch: $ARCH_INFO"
```

(Adjust product path discovery if Task 1's build output differs; keep the script signing-neutral — no codesign overrides.)

- [ ] **Step 2: Run it**

`./scripts/build-mac.sh beta` → expect the built+arch line, arch showing `arm64` (not `x86_64`, not `arm64e`). Fix and re-run until clean.

- [ ] **Step 3: Launch smoke + screenshot**

```bash
open build/macos/beta/SocialMediaManager.app
sleep 4
screencapture -x /tmp/mac-smoke-main.png
```

Read `/tmp/mac-smoke-main.png` (Read tool renders images). Acceptance: the app window renders (hexagon grid or empty state — whichever the store holds), no crash dialog, native Mac chrome (title bar, menu bar shows the app). If `screencapture` is blocked by Screen Recording permission, record it and use `log show --last 2m --predicate 'processImagePath CONTAINS "SocialMediaManager"'` + a second screenshot attempt as evidence.

Interaction smoke (Settings sheet, create-post form): try AppleScript System Events clicks ONLY if accessibility permission is already granted; if a permission prompt appears, do NOT grant it — record "interaction smoke deferred to manual marker" and rely on the render smoke + unit coverage. Quit the app cleanly afterwards (`osascript -e 'quit app "SocialMediaManager"'` or pkill by exact bundle id).

- [ ] **Step 4: Fix runtime issues if any**

If the smoke exposes a platform bug (sheet sizing, image rendering, menu), fix minimally under `#if os(macOS)`, re-run Steps 2–3, and record each fix in the report. iOS suites do NOT need re-running unless an iOS file changed (if one did, re-run Step 5 of Task 1).

- [ ] **Step 5: Commit**

```bash
git add scripts/build-mac.sh
git commit -m "Add macOS build script (beta/release flavors)

Co-Authored-By: Claude Code <noreply@anthropic.com>"
```

(Include any Step 4 fix files.)

---

### Task 3: Full verification, PR, and merge (pre-approved)

**Files:**
- Modify: `docs/ROADMAP.md`

- [ ] **Step 1: Full iOS regression at final HEAD**

```bash
mkdir -p /Users/df/git/SocialMediaManager/.superpowers/sdd/2026-12-07-macos-target
xcodebuild test -scheme SocialMediaManager -destination 'platform=iOS Simulator,id=58D35A7C-9456-4C9A-94D0-EF40EDA747BB' > /Users/df/git/SocialMediaManager/.superpowers/sdd/2026-12-07-macos-target/full-suite-iphone.log 2>&1
xcodebuild test -scheme SocialMediaManager -destination 'platform=iOS Simulator,id=506BEC3B-40A8-469D-B242-AE88A11DFC75' -only-testing:SocialMediaManagerUITests > /Users/df/git/SocialMediaManager/.superpowers/sdd/2026-12-07-macos-target/full-suite-ipad.log 2>&1
grep -cE "Test case .*passed" /Users/df/git/SocialMediaManager/.superpowers/sdd/2026-12-07-macos-target/full-suite-*.log
grep -E "Test case .*failed|TEST FAILED|TEST SUCCEEDED" /Users/df/git/SocialMediaManager/.superpowers/sdd/2026-12-07-macos-target/full-suite-*.log | head
```

(Sequential; background if >10min.) Expected: iPhone `TEST SUCCEEDED` 0 failures (~213 passed / 4 skipped); iPad `TEST SUCCEEDED` 0 failures (15). Investigate ANY failure — no flakiness assumptions without a rerun.

- [ ] **Step 2: Re-verify the macOS build at final HEAD**

`./scripts/build-mac.sh release` → success + arm64 (the release flavor also gets exercised once).

- [ ] **Step 3: ROADMAP**

Mark increment 4 complete (PR #, merged date) and increment 5 as next; note manual markers (Mac OAuth consent on a real Google account; physical-Mac interaction smoke if deferred).

- [ ] **Step 4: Push, PR, merge**

```bash
git push -u origin feature/macos-target
gh pr create --base main --head feature/macos-target \
  --title "Native macOS target: multiplatform build + package script (increment 4)" \
  --body "$(cat <<'EOF'
## What

Fourth increment of the App Store prep program — the Mac version, per `docs/superpowers/specs/2026-12-07-macos-target-design.md`.

- The existing SwiftUI target now builds as a **native macOS 26+ app, arm64 only** (user decisions: current-gen macOS + Apple Silicon; GitHub-Releases distribution rules out Designed-for-iPad, multiplatform rules out Catalyst). The target already declared `macosx` in SUPPORTED_PLATFORMS; the work was the deployment setting + six audited UIKit call sites ported behind `#if canImport(UIKit)`/`#else` via a shared `PlatformImage` bridge.
- **`scripts/build-mac.sh [beta|release]`** produces `build/macos/<flavor>/SocialMediaManager.app` — the decoupled packaging seam increment 5 extends with Developer ID signing, notarization, and DMG (user decision: Mac packages ship independently of the App Store flow).
- iOS rendering paths are byte-equivalent under the UIKit branches; all iOS/iPad suites green unchanged.

## Testing

- macOS: `platform=macOS,arch=arm64` BUILD SUCCEEDED; `build-mac.sh beta` and `release` both produce an arm64 .app; launched on this machine with screenshot evidence (render smoke; interaction smoke depth recorded in the PR thread).
- iPhone full suite: <N> passed / 4 skipped / 0 failed. iPad UI target: 15 / 0.

## Manual verification pending

1. Google OAuth consent flow on Mac (ASWebAuthenticationSession presentation-anchor branch is new code; needs a real Google account).
2. Physical-Mac interaction smoke (Settings/create sheets) if deferred here for accessibility permissions.
3. Increment 5: Developer ID signing + notarization + DMG + GitHub Releases upload on top of the script.

Spec: `docs/superpowers/specs/2026-12-07-macos-target-design.md`
Plan: `docs/superpowers/plans/2026-12-07-macos-target.md`

🤖 Generated with [Claude Code](https://claude.com/claude-code)
EOF
)"
gh pr merge <n> --merge --repo svastrum/SocialMediaManager
```

Replace `<N>` with the iPhone-run count. Merge WITHOUT waiting (standing pre-approval), then sync main, delete the branch locally+remotely, restore any stashed pre-existing deletions, and report.

- [ ] **Step 5: Report** — PR URL, merge commit, suite numbers, script usage, markers. Stop (increment 5 — DMG/notarization — is the next cycle).
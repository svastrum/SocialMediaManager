# iPad polish Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Give the iPad a HIG-idiomatic experience: posts grid sidebar + detail column via `NavigationSplitView`, adaptive layout, minimal keyboard shortcuts — with iPhone behavior preserved by one adaptive code path.

**Architecture:** `PostsView` converts from `NavigationStack` + `NavigationLink` pushes to a two-column `NavigationSplitView` driven by ID-based selection (`@State selectedPostID` resolved against the `@Query` results, so deleting the selected post auto-clears to the placeholder). Settings/Create/Help stay sheets. UI verification gains an iPad simulator destination alongside the untouched iPhone suites.

**Tech Stack:** Swift 6 (strict concurrency), SwiftUI (NavigationSplitView, List selection, keyboardShortcut), SwiftData `@Query`, XCTest UI tests, xcodebuild, simctl screenshots.

**Spec:** `docs/superpowers/specs/2026-12-07-ipad-polish-design.md`

**Execution order:** 1 → 2 → 3 → 4 → 5.

## Global Constraints

- No external dependencies; Swift 6 strict concurrency; user-facing strings via `AppStrings` (`String(localized:)`).
- iPhone behavior is sacred: the existing `SocialMediaManagerUITests` (PlatformSetupUITests, launch test) must stay green UNCHANGED — toolbar button labels "Add post" and "Settings" and all queryable text stay byte-identical.
- UI-test runs: `-scheme SocialMediaManager -destination <dest>`; iPhone dest = `platform=iOS Simulator,id=58D35A7C-9456-4C9A-94D0-EF40EDA747BB`; iPad dest = uqid chosen in Task 1 Step 1 (record it). Never run two concurrent xcodebuild processes; if a run fails with simulator/service errors unrelated to your changes, wait 90s and retry once.
- TDD where testable: the iPad UI suite (Task 1) is written first and its RED/GREEN states recorded per test.
- Commit trailer: `Co-Authored-By: Claude Code <noreply@anthropic.com>`; PR body ends with `🤖 Generated with [Claude Code](https://claude.com/claude-code)`.
- Never stage the two pre-existing unstaged deletions (`.claude/settings.json`, the 2026-05-11 txt).
- User pre-approved autonomous PR merge on green tests (2026-12-06 standing approval) — report the merge.
- Headless environment: no Simulator GUI; visual verification is `xcrun simctl io <udid> screenshot` + reading the PNGs.

## File Structure

| File | Responsibility | Task |
|---|---|---|
| Create `SocialMediaManagerUITests/iPadPolishUITests.swift` | iPad layout suite (destination = iPad uqid) | 1 |
| Modify `SocialMediaManager/Posts/PostsView.swift` | NavigationSplitView + ID-based selection + placeholder detail | 2 |
| Modify `SocialMediaManager/Logic/AppStrings.swift` | `PostsView.selectPostTitle` placeholder string | 2 |
| Modify `SocialMediaManager/Posts/PostDetailView.swift` | ~600pt max-width readable column | 3 |
| Modify `SocialMediaManager/Posts/PostHexagonView.swift` / `CustomViews/HexagonLayout.swift` | Hexagon sizing within sidebar (only if screenshots demand) | 3 |
| Modify `SocialMediaManager/Posts/PostsView.swift` | ⌘N / ⌘, shortcuts; sheet presentation adjustments ONLY if §2 verification demands | 4 |
| Modify `docs/ROADMAP.md` | Increment-3 status | 5 |

---

### Task 1: iPad UI suite (RED baseline)

**Files:**
- Create: `SocialMediaManagerUITests/iPadPolishUITests.swift`

**Interfaces:**
- Consumes: existing app UI (labels "Add post", "Settings"; post titles as static text).
- Produces: the iPad destination workflow used by Tasks 2–4; the uqid recorded here: `506BEC3B-40A8-469D-B242-AE88A11DFC75` (iPad Pro 13-inch (M5), iOS 26.1 — the M4 iPad devices only exist on iOS 26.0 runtimes, but the UI-test target's deployment target requires iOS Simulator 26.1; the M5 13-inch is the first iPad Pro in the 26.1 runtime and matches the intended size class).

- [ ] **Step 1: Choose and record the iPad simulator**

Run: `xcrun simctl list devices available | grep -E "iPad Pro 13-inch \(M4\)|iPad Pro 11-inch \(M4\)"` and pick the FIRST available uqid on an iOS 26.x runtime. Verify it boots: `xcrun simctl boot <uqid> 2>&1 || true; xcrun simctl bootstatus <uqid> -b`. Record the uqid in this plan's Task 1 Interfaces line and use it as `IPAD_DEST` in every xcodebuild command below.

- [ ] **Step 2: Write the iPad suite**

Create `SocialMediaManagerUITests/iPadPolishUITests.swift`. It mirrors the helper patterns of `PlatformSetupUITests` (private helpers duplicated — UI-test files stay self-contained):

```swift
//
//  iPadPolishUITests.swift
//  SocialMediaManagerUITests
//
//  Created by D on 2026-12-07.
//
//  Runs against the iPad destination (see plan Task 1): layout adaptation that
//  only exists at regular width. iPhone suites remain the compact-width gate.
//

import XCTest

final class iPadPolishUITests: XCTestCase {

    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launch()
    }

    // MARK: Helpers (mirrors PlatformSetupUITests)

    @MainActor
    private func clearField(_ field: XCUIElement) {
        field.tap()
        field.press(forDuration: 0.5)
        let selectAll = app.menuItems["Select All"]
        if selectAll.waitForExistence(timeout: 2) {
            selectAll.tap()
        }
        field.typeText(" ")
    }

    /// Seeds one post through the only publishable path (Telegram configured),
    /// tolerating the failed publish (fake credentials) — the post persists.
    @MainActor
    private func seedOnePost(title: String) {
        app.buttons["Settings"].tap()
        let botToken = app.secureTextFields["Bot Token"]
        XCTAssertTrue(botToken.waitForExistence(timeout: 5))
        clearField(botToken)
        clearField(app.textFields["Chat ID"])
        botToken.tap()
        botToken.typeText("test-bot-token")
        app.textFields["Chat ID"].tap()
        app.textFields["Chat ID"].typeText("123456")
        app.buttons["Save"].tap()

        app.buttons["Add post"].tap()
        // Entry form fields are titled by their placeholders (AppStrings.PostEntry):
        // titlePlaceholder = "Title", contentPlaceholder = "Post content" — same query
        // pattern as the proven textFields["Chat ID"] in PlatformSetupUITests.
        let titleField = app.textFields["Title"]
        XCTAssertTrue(titleField.waitForExistence(timeout: 5), "Title field missing from entry form")
        titleField.tap()
        titleField.typeText(title)
        let contentField = app.textFields["Post content"]
        if contentField.exists {
            contentField.tap()
            contentField.typeText("iPad seed content")
        } else if let content = app.textViews.firstMatch.exists ? app.textViews.firstMatch : nil {
            content.tap()
            content.typeText("iPad seed content")
        }
        // Select Telegram (only configured platform).
        let telegramToggle = app.switches["Telegram"]
        XCTAssertTrue(telegramToggle.waitForExistence(timeout: 5), "Telegram should be the configured platform")
        telegramToggle.tap()
        app.buttons["Post"].tap()
        // Publish fails (fake credentials): dismiss the error alert if shown, then cancel out.
        let okButton = app.buttons["OK"]
        if okButton.waitForExistence(timeout: 5) { okButton.tap() }
        let cancelButton = app.buttons["Cancel"]
        if cancelButton.waitForExistence(timeout: 2) { cancelButton.tap() }
        // Cancel-with-content shows a confirmation; confirm discard/close.
        let discard = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Discard' OR label CONTAINS 'Delete' OR label CONTAINS 'Cancel'")).firstMatch
        if discard.waitForExistence(timeout: 2) { discard.tap() }
    }

    // MARK: Tests

    @MainActor
    func testLaunchShowsToolbarAndGrid() throws {
        XCTAssertTrue(app.buttons["Add post"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Settings"].exists)
    }

    @MainActor
    func testSeededPostAppearsAndOpensInDetail() throws {
        let title = "iPad Seed \(UUID().uuidString.prefix(6))"
        seedOnePost(title: String(title))

        // The hexagon shows the title; tapping it must reveal the detail.
        let hexagonTitle = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", title)).firstMatch
        XCTAssertTrue(hexagonTitle.waitForExistence(timeout: 5), "Seeded post title not visible in the grid")
        hexagonTitle.tap()

        // Detail view shows the post title as its navigation title and the content.
        let detailTitle = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", title)).firstMatch
        XCTAssertTrue(detailTitle.waitForExistence(timeout: 5), "Post title not visible after tap")
        XCTAssertTrue(app.buttons["Delete"].exists, "Detail view Delete button missing")
    }

    @MainActor
    func testSettingsSheetOpens() throws {
        app.buttons["Settings"].tap()
        XCTAssertTrue(app.secureTextFields["Bot Token"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testCreateSheetOpens() throws {
        app.buttons["Add post"].tap()
        XCTAssertTrue(app.buttons["Cancel"].waitForExistence(timeout: 5) || app.buttons["Post"].exists)
    }
}
```

Notes for the implementer: the field queries above use the app's real placeholder strings ("Title", "Post content" — verified in AppStrings.swift lines 19–20) following the proven `textFields["Chat ID"]` pattern; if the content editor (`TextField(axis: .vertical)`) surfaces as a text view instead of a text field on the iPad destination, adjust the query live and record the actual element type. Keep the seed flow's tolerance for the failed-publish alert.

- [ ] **Step 3: Run the suite on the iPad destination and record RED/GREEN per test**

Run: `xcodebuild test -scheme SocialMediaManager -destination 'platform=iOS Simulator,id=<IPAD_DEST>' -only-testing:SocialMediaManagerUITests/iPadPolishUITests 2>&1 | grep -E "Test case|TEST" | head`
Expected on the CURRENT (pre-refactor) app: `testLaunchShowsToolbarAndGrid`, `testSettingsSheetOpens`, `testCreateSheetOpens` PASS (the stack UI works on iPad today); `testSeededPostAppearsAndOpensInDetail` FAILS (no detail column; the tap pushes full-screen and/or the Delete-button assertion differs) — RECORD the actual per-test results. If the seed flow itself fails, fix the SEEDING code (not the assertions) until the seed deterministically produces a post; the detail assertion stays RED until Task 2.

- [ ] **Step 4: Commit**

```bash
git add SocialMediaManagerUITests/iPadPolishUITests.swift docs/superpowers/plans/2026-12-07-ipad-polish.md
git commit -m "Add iPad UI test suite with recorded RED baseline

Co-Authored-By: Claude Code <noreply@anthropic.com>"
```

---

### Task 2: NavigationSplitView conversion

**Files:**
- Modify: `SocialMediaManager/Posts/PostsView.swift`
- Modify: `SocialMediaManager/Logic/AppStrings.swift` (PostsView group)

**Interfaces:**
- Consumes: Task 1's iPad suite (the detail test flips RED→GREEN); `PostDetailView(post:)` unchanged; `PostDeletion.delete(_:context:)` unchanged; `AppStrings.PostsView` (add `selectPostTitle`).
- Produces: selection-driven split view used by Tasks 3–4; iPhone suites stay green unchanged.

**Mechanism decision (spec §1, Open item 1) — prototype gate, in this order:**

- **Candidate A (expected winner): selection-driven `List` sidebar.** `List(selection: $selectedPostID)` whose rows are `PostHexagonView` tiles; detail column renders from the resolved selection. Documented to drive the detail column at regular width AND auto-push at compact width. Cost: single-column rows (no multi-column grid) — acceptable because the sidebar is narrow; record the deviation from spec §3's multi-column goal.
- **Candidate B (only if A's screenshots disappoint): `LazyVGrid` of selection buttons.** Acceptable ONLY if it passes the iPad detail test AND the iPhone suite with NO size-class branching (state-driven detail does not push at compact width — if it doesn't work on iPhone unaided, B is disqualified and A ships).

Implement A first; screenshot both widths; move to B only on a documented failure of A's acceptance criteria.

- [ ] **Step 1: Add the placeholder string**

In `AppStrings.swift`, inside `public struct PostsView` (create the struct if the group doesn't exist — match the file's existing nesting style):

```swift
        public static let selectPostTitle = String(localized: "Select a post")
        public static let selectPostMessage = String(localized: "Choose a post from the list to see its details and publication status.")
```

- [ ] **Step 2: Convert PostsView (Candidate A)**

Replace `PostsView`'s `body` with (labels byte-identical; `.task` sweeper and sheets preserved):

```swift
    /// SocialMediaPost declares `public var id: UUID` — UUID is the selection key
    /// (Identifiable.ID), NOT persistentModelID.
    @State private var selectedPostID: UUID?

    var body: some View {
        NavigationSplitView {
            List(selection: $selectedPostID) {
                ForEach(posts) { post in
                    PostHexagonView(post: post)
                        .tag(post.id)
                        .listRowInsets(EdgeInsets(top: 8, leading: 8, bottom: 8, trailing: 8))
                        .listRowBackground(Color.clear)
                }
            }
            .listStyle(.plain)
            .overlay {
                if posts.isEmpty {
                    ContentUnavailableView {
                        Label(
                            AppStrings.PostsView.noPostsTitle,
                            systemImage: "exclamationmark.circle.fill"
                        )
                    } description: {
                        Text(AppStrings.PostsView.noPostsMessage)
                    }
                }
            }
            .navigationTitle(AppStrings.PostsView.navigationTitle)
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button("Add post", systemImage: "plus") {
                        showCreatePost = true
                    }
                    .keyboardShortcut("n", modifiers: .command)
                }
                ToolbarItem(placement: .primaryAction) {
                    Button("Settings", systemImage: "gear") {
                        showSettings = true
                    }
                    .keyboardShortcut(",", modifiers: .command)
                }
            }
        } detail: {
            if let selectedPost {
                PostDetailView(post: selectedPost)
            } else {
                ContentUnavailableView {
                    Label(AppStrings.PostsView.selectPostTitle, systemImage: "sidebar.left")
                } description: {
                    Text(AppStrings.PostsView.selectPostMessage)
                }
            }
        }
        .sheet(isPresented: $showSettings) {
            SettingsView()
        }
        .sheet(isPresented: $showCreatePost) {
            NavigationStack {
                PostEntryView()
            }
        }
    }

    /// ID-based selection resolved against the query: deleting the selected post
    /// (or any requery) falls back to the placeholder automatically.
    private var selectedPost: SocialMediaPost? {
        guard let selectedPostID else { return nil }
        return posts.first { $0.id == selectedPostID }
    }
```

(Keyboard shortcuts ride along here — they are one modifier each; Task 4 only verifies. Selection keys on the model's own `id: UUID` on both sides — `.tag(post.id)` and the resolver — so no PersistentIdentifier/UUID mixing.)

Delete the old `pathItems` computed property and the outer `NavigationStack`; keep `.task { MediaOrphanSweeper... }` — move it onto the `List` (sidebar) so it still runs at launch.

- [ ] **Step 3: Verify — iPad suite GREEN, iPhone suite GREEN**

Run (never concurrently):
1. `xcodebuild test -scheme SocialMediaManager -destination 'platform=iOS Simulator,id=<IPAD_DEST>' -only-testing:SocialMediaManagerUITests/iPadPolishUITests` → ALL PASS (the detail test flips; if it doesn't, the mechanism failed its acceptance gate — evaluate Candidate B per the decision rule and record).
2. `xcodebuild test -scheme SocialMediaManager -destination 'platform=iOS Simulator,id=58D35A7C-9456-4C9A-94D0-EF40EDA747BB' -only-testing:SocialMediaManagerUITests/PlatformSetupUITests` → ALL PASS unchanged (labels preserved; compact push behavior intact).
3. `xcodebuild build -scheme SocialMediaManager -destination 'platform=iOS Simulator,id=58D35A7C-9456-4C9A-94D0-EF40EDA747BB'` → BUILD SUCCEEDED (unit tests unaffected by Task 2; full suite runs in Task 5).

- [ ] **Step 4: Screenshot both widths (visual record)**

```bash
xcrun simctl boot <IPHONE_UDID> 2>&1 || true
xcrun simctl terminate <IPHONE_UDID> com.azona.productivity.SocialMediaManager 2>/dev/null || true
# launch app on each simulator via xcrun simctl launch, then:
xcrun simctl io <IPAD_DEST> screenshot /tmp/ipad-split.png
xcrun simctl io 58D35A7C-9456-4C9A-94D0-EF40EDA747BB screenshot /tmp/iphone-stack.png
```

Read both PNGs (Read tool renders images). Acceptance: iPad shows sidebar + detail (or placeholder) side by side; iPhone shows the single-column stack exactly as before. If Candidate A fails acceptance, execute the Candidate B gate and record the outcome either way.

- [ ] **Step 5: Commit**

```bash
git add SocialMediaManager/Posts/PostsView.swift SocialMediaManager/Logic/AppStrings.swift
git commit -m "Convert PostsView to NavigationSplitView with ID-based selection

Co-Authored-By: Claude Code <noreply@anthropic.com>"
```
---

### Task 3: Layout adaptation

**Files:**
- Modify: `SocialMediaManager/Posts/PostDetailView.swift`
- Modify (only if screenshots demand): `SocialMediaManager/Posts/PostHexagonView.swift`, `SocialMediaManager/CustomViews/HexagonLayout.swift`

**Interfaces:**
- Consumes: Task 2's split view; `PostDetailView(post:)` external interface UNCHANGED (the max-width wrapper is internal).
- Produces: readable detail column on 13" screens; hexagons sized for the sidebar.

- [ ] **Step 1: Constrain the detail content width**

In `PostDetailView.body`, wrap the existing `ScrollView` content constraint (external interface untouched):

```swift
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                contentStack
                publicationStatusSection
            }
            .frame(maxWidth: 600)
            .frame(maxWidth: .infinity)   // center the constrained column
        }
        // ... existing padding/.navigationTitle/.toolbar/.alert/.onChange chain unchanged ...
    }
```

(The second `.frame(maxWidth: .infinity)` centers the 600pt column. Verify visually — if the toolbar/title alignment looks off-center relative to content, adjust to `.frame(maxWidth: 600, alignment: .center)` placement and record.)

- [ ] **Step 2: Screenshot-driven hexagon check**

Reuse Task 2's screenshot commands (fresh installs/dirty stores acceptable — seed a post if the grid is empty, or read the empty-state screenshots). Inspect `/tmp/ipad-split.png`:
- Hexagon tiles fit the sidebar width without clipping (standard 200 pt should fit a ~320 pt sidebar; if the sidebar is wider and tiles look sparse, that is ACCEPTABLE for v1 — do not add multi-column logic).
- If tiles clip or overflow: scale `HexagonLayout.standard.size` down or make `PostHexagonView` width-relative (`GeometryReader` inside the row) — minimal change, record which.

- [ ] **Step 3: Verify both suites**

Re-run the iPad suite and the iPhone PlatformSetupUITests (commands as Task 2 Step 3). All green.

- [ ] **Step 4: Commit**

```bash
git add SocialMediaManager/Posts/PostDetailView.swift SocialMediaManager/Posts/PostHexagonView.swift SocialMediaManager/CustomViews/HexagonLayout.swift
git commit -m "Adapt detail and hexagon layouts for iPad width classes

Co-Authored-By: Claude Code <noreply@anthropic.com>"
```

---

### Task 4: Shortcuts + sheet presentation verification

**Files:**
- Verify/Modify: `SocialMediaManager/Posts/PostsView.swift` (shortcuts landed in Task 2; this task verifies and adjusts SHEETS only if needed)

**Interfaces:**
- Consumes: Task 2's `.keyboardShortcut` modifiers; the running app on both simulators.
- Produces: recorded sheet-presentation verdict (spec §2) and any presentation modifier added.

- [ ] **Step 1: Screenshot the sheets on iPad**

With the app running on the iPad simulator: open Settings (tap the toolbar gear — or press ⌘, via `xcrun simctl io` key events is NOT available; tap instead), screenshot; same for Add post. Read the PNGs.

Acceptance per spec §2: sheets present as centered form-style panels with readable widths. iPadOS's default `.sheet` presentation on iPad is already a centered panel — EXPECT a no-op. Only if a sheet presents edge-to-edge or unreadably wide: add `.presentationDetents([.medium, .large])` or `.presentationSizing(.form)`-era modifiers available on the SDK, re-screenshot, and record the change.

- [ ] **Step 2: Verify shortcuts compile-time presence + functional smoke**

`grep -n "keyboardShortcut" SocialMediaManager/Posts/PostsView.swift` shows both modifiers (⌘N, ⌘,). Functional keyboard testing is not available headless (no hardware keyboard injection in simctl) — record this as a manual-verification marker for the PR (press ⌘N/⌘, on a real iPad or with the Simulator's hardware-keyboard passthrough).

- [ ] **Step 3: Re-run both UI suites** (commands as Task 2 Step 3) — all green.

- [ ] **Step 4: Commit (only if sheets changed)**

```bash
git add SocialMediaManager/Posts/PostsView.swift
git commit -m "Adjust iPad sheet presentation per screenshot verification

Co-Authored-By: Claude Code <noreply@anthropic.com>"
```

If no change was needed, record the verdict in the Task 4 report instead and skip the commit.

---

### Task 5: Full verification, PR, and merge (pre-approved)

**Files:**
- Modify: `docs/ROADMAP.md`

- [ ] **Step 1: Full suite on BOTH destinations**

```bash
mkdir -p /Users/df/git/SocialMediaManager/.superpowers/sdd/2026-12-07-ipad-polish
xcodebuild test -scheme SocialMediaManager -destination 'platform=iOS Simulator,id=58D35A7C-9456-4C9A-94D0-EF40EDA747BB' > /Users/df/git/SocialMediaManager/.superpowers/sdd/2026-12-07-ipad-polish/full-suite-iphone.log 2>&1
xcodebuild test -scheme SocialMediaManager -destination 'platform=iOS Simulator,id=<IPAD_DEST>' -only-testing:SocialMediaManagerUITests > /Users/df/git/SocialMediaManager/.superpowers/sdd/2026-12-07-ipad-polish/full-suite-ipad.log 2>&1
grep -cE "Test case .*passed" /Users/df/git/SocialMediaManager/.superpowers/sdd/2026-12-07-ipad-polish/full-suite-*.log
grep -E "Test case .*failed|TEST FAILED|TEST SUCCEEDED" /Users/df/git/SocialMediaManager/.superpowers/sdd/2026-12-07-ipad-polish/full-suite-*.log | head
```

(Background the runs if they exceed the foreground timeout; never run the two xcodebuild invocations concurrently — sequential only.)
Expected: iPhone run `** TEST SUCCEEDED **` with the pre-existing counts (~209 passed, 0 failed — compare FAILURES, not exact counts); iPad run `** TEST SUCCEEDED **` with the iPadPolishUITests + launch test green. Investigate ANY failure before proceeding — no flakiness assumptions without a rerun.

- [ ] **Step 2: Update ROADMAP**

Mark increment 3 complete in the App Store prep program section (one line, matching the existing style), and note the manual-verification marker added in Task 4 Step 2 (keyboard shortcuts).

- [ ] **Step 3: Push, PR, merge**

```bash
git push -u origin feature/ipad-polish
gh pr create --base main --head feature/ipad-polish \
  --title "iPad polish: split-view navigation, adaptive layout, shortcuts (increment 3)" \
  --body "$(cat <<'EOF'
## What

Third increment of the App Store prep program — a credible iPad experience per the approved design (`docs/superpowers/specs/2026-12-07-ipad-polish-design.md`).

- `PostsView` converts to a two-column `NavigationSplitView`: hexagon-grid sidebar (selection-driven List rows) + `PostDetailView` detail column with a "Select a post" placeholder. ID-based selection resolved against `@Query` — deleting the selected post falls back to the placeholder automatically. Compact width collapses to the existing iPhone stack behavior (one code path).
- Detail content constrained to a ~600pt readable column; hexagon tiles verified against sidebar width.
- Minimal keyboard shortcuts: ⌘N (new post), ⌘, (Settings).
- Sheets: verified against iPadOS default centered-panel presentation (change only if screenshots demanded it — recorded in the PR review thread).
- New iPad UI suite (4 tests) runs on an iPad Pro simulator destination; existing iPhone suites untouched and green.

## Testing

iPhone full suite: <N> passed / 0 failed. iPad suite: 4/4 passed (RED baseline recorded in Task 1 of the plan before the refactor). Screenshot verification at both width classes.

## Manual verification pending

1. Keyboard shortcuts (⌘N / ⌘,) — no headless keyboard injection; test on a real iPad or via Simulator hardware-keyboard passthrough.
2. Sheet presentation on a physical iPad (simulator screenshots recorded in the branch).

Spec: `docs/superpowers/specs/2026-12-07-ipad-polish-design.md`
Plan: `docs/superpowers/plans/2026-12-07-ipad-polish.md`

🤖 Generated with [Claude Code](https://claude.com/claude-code)
EOF
)"
gh pr merge <n> --merge --repo svastrum/SocialMediaManager
```

Replace `<N>` with the iPhone-run passing count. Merge WITHOUT waiting for review (user pre-approval 2026-12-06), then sync main, delete the feature branch locally and remotely, and report.

- [ ] **Step 4: Report** — PR URL, merge commit, both suite results, markers. Stop (increment 4 — universal/Mac decision — is a fresh design cycle).

# Post UX 6b (editor) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Replace the compose content `TextField` with a `UITextView`-backed editor that exposes system Writing Tools (request 12) plus a four-button markdown-convention formatting toolbar (request 11), keeping plain-String storage, character limits, and the macOS build green.

**Architecture:** A pure, unit-tested `MarkdownFormatting.insertMarker` core; a `MarkdownEditor` view (UIKit `UITextView` representable + toolbar on iOS/iPadOS, `TextEditor` fallback on macOS) that owns selection-aware marker insertion; `PostEntryView` swaps its content field for the editor.

**Tech Stack:** Swift 6 (strict concurrency), SwiftUI + UIViewRepresentable, UIKit UITextView, Swift Testing / XCTest UI tests, xcodebuild (iOS + macOS destinations).

**Spec:** `docs/superpowers/specs/2026-12-08-post-ux-6b-editor-design.md`

**Execution order:** 1 → 2 → 3.

## Global Constraints

- Storage stays `content: String` — no attributed/rich model changes; publish paths untouched.
- Character-limit behavior UNCHANGED: `characterCount`/`characterLimit`/red-overflow display in `PostEntryView` stay exactly as-is; toolbar insertions count and overflow is allowed-and-shown (spec decision 4).
- iOS invariance: existing suites stay green; new UI tests go into `PlatformSetupUITests` (same class — keychain serialization) or a new non-keychain class ONLY if it writes no credentials (the new editor tests don't need Keychain — a separate class is acceptable here IF it launches with default state; prefer PlatformSetupUITests to be safe).
- macOS build stays green: the `#if canImport(UIKit)` fallback must compile for `platform=macOS,arch=arm64`.
- TDD: Task 1 is pure TDD (RED→GREEN on the marker matrix); Task 2's UI tests are written before the integration swap where practical (editor-absent RED is the TextField→TextView query).
- xcodebuild: never two concurrent processes. Destinations: iPhone id=58D35A7C-9456-4C9A-94D0-EF40EDA747BB; iPad id=506BEC3B-40A8-469D-B242-AE88A11DFC75; macOS `'platform=macOS,arch=arm64'`. KNOWN FLAKE: PlatformSetupUITests full-run timeouts — rerun class + full suite once before declaring regression.
- Commit trailer: `Co-Authored-By: Claude Code <noreply@anthropic.com>`; PR body ends with `🤖 Generated with [Claude Code](https://claude.com/claude-code)`.
- Never stage the two pre-existing unstaged deletions (`.claude/settings.json`, the 2026-05-11 txt).
- User pre-approved autonomous PR merge on green (standing) — report the merge.

## File Structure

| File | Responsibility | Task |
|---|---|---|
| Create `SocialMediaManager/Logic/MarkdownFormatting.swift` | Pure `insertMarker` core + `MarkdownMarker` enum | 1 |
| Create `SocialMediaManagerTests/MarkdownFormattingTests.swift` | Marker-matrix unit tests | 1 |
| Create `SocialMediaManager/CustomViews/MarkdownEditor.swift` | Editor view: UITextView representable + toolbar (iOS) / TextEditor fallback (macOS) | 2 |
| Modify `SocialMediaManager/Logic/AppStrings.swift` | `ContentEditor` group (button labels) | 2 |
| Modify `SocialMediaManager/Posts/PostEntryView.swift` | Swap content TextField → MarkdownEditor (~line 266) | 2 |
| Modify `SocialMediaManagerUITests/PlatformSetupUITests.swift` | Editor + toolbar UI tests | 2 |

---

### Task 1: insertMarker pure core (TDD)

**Files:**
- Create: `SocialMediaManager/Logic/MarkdownFormatting.swift`
- Create: `SocialMediaManagerTests/MarkdownFormattingTests.swift`

**Interfaces:**
- Consumes: nothing.
- Produces (Task 2 consumes these):
  - `enum MarkdownMarker { case bold, italic, list, link }`
  - `enum MarkdownFormatting { static func insertMarker(_ marker: MarkdownMarker, into text: String, selection: NSRange?) -> (text: String, selection: NSRange) }`
  - Semantics (NSString/UTF-16 NSRange space): bold wraps the selection `**…**` (or inserts `**bold**` with selection over `bold`); italic `*…*` (or `*italic*`, selection over `italic`); list prefixes the CURRENT LINE of the selection start (or insertion point) with `- ` and shifts any selection by +2; link inserts `[link](url)` with selection over `link`. No selection (or nil) → insert at end. Empty text → insert at 0. Multi-line selections: only the selection-start's line is prefixed (v1, recorded).

- [ ] **Step 1: Write the failing tests**

Create `SocialMediaManagerTests/MarkdownFormattingTests.swift` (match the repo's Swift Testing style):

```swift
//
//  MarkdownFormattingTests.swift
//  SocialMediaManagerTests
//
//  Created by D on 2026-12-08.
//

import Foundation
import Testing
@testable import SocialMediaManager

struct MarkdownFormattingTests {
    private func ns(_ s: String) -> NSRange {
        NSRange(s.startIndex, s.endIndex, within: s)
    }

    @Test func boldWrapsSelection() {
        let (text, selection) = MarkdownFormatting.insertMarker(
            .bold, into: "hello world", selection: NSRange(location: 6, length: 5))
        #expect(text == "hello **world**")
        #expect(selection.location == 8 && selection.length == 5, "selection covers the wrapped words")
    }

    @Test func boldWithoutSelectionInsertsPlaceholder() {
        let (text, selection) = MarkdownFormatting.insertMarker(.bold, into: "hi ", selection: nil)
        #expect(text == "hi **bold**")
        #expect(text[(text.index(text.startIndex, offsetBy: 5))...] == "bold**")
        #expect(selection.location == 5 && selection.length == 4, "selection covers 'bold'")
    }

    @Test func italicWrapsAndInserts() {
        let (wrapped, wrappedSel) = MarkdownFormatting.insertMarker(
            .italic, into: "abc def", selection: NSRange(location: 4, length: 3))
        #expect(wrapped == "abc *def*")
        #expect(wrappedSel.location == 5 && wrappedSel.length == 3)
        let (inserted, insertedSel) = MarkdownFormatting.insertMarker(.italic, into: "", selection: nil)
        #expect(inserted == "*italic*")
        #expect(insertedSel.location == 1 && insertedSel.length == 6)
    }

    @Test func listPrefixesCurrentLineAndShiftsSelection() {
        let (text, selection) = MarkdownFormatting.insertMarker(
            .list, into: "first\nsecond line", selection: NSRange(location: 8, length: 6))
        #expect(text == "first\n- second line")
        #expect(selection.location == 10 && selection.length == 6, "selection shifted by 2")
        // Insertion point at line start (no selection):
        let (atStart, startSel) = MarkdownFormatting.insertMarker(.list, into: "alpha\nbeta", selection: NSRange(location: 6, length: 0))
        #expect(atStart == "alpha\n- beta")
        #expect(startSel.location == 8)
    }

    @Test func linkInsertsPlaceholderWithSelectionOnLinkWord() {
        let (text, selection) = MarkdownFormatting.insertMarker(.link, into: "see ", selection: nil)
        #expect(text == "see [link](url)")
        #expect(selection.location == 5 && selection.length == 4, "selection covers 'link'")
    }

    @Test func emptyTextInsertsAtZero() {
        let (text, selection) = MarkdownFormatting.insertMarker(.bold, into: "", selection: nil)
        #expect(text == "**bold**")
        #expect(selection.location == 2 && selection.length == 4)
    }

    @Test func insertionBeyondAnyLimitStillInserts() {
        // Spec decision 4: overflow allowed, counter shows red — the pure function never refuses.
        let long = String(repeating: "x", count: 5000)
        let (text, _) = MarkdownFormatting.insertMarker(.bold, into: long, selection: nil)
        #expect(text.count == long.count + 8)
    }
}
```

(Implementer: verify each expected NSRange arithmetic against the implementation as written — the
tests ARE the spec; if an expectation is wrong, fix the TEST only with a recorded rationale, never
the semantics above.)

- [ ] **Step 2: Run to verify failure**

Run: `xcodebuild test -scheme SocialMediaManager -destination 'platform=iOS Simulator,id=58D35A7C-9456-4C9A-94D0-EF40EDA747BB' -only-testing:SocialMediaManagerTests/MarkdownFormattingTests 2>&1 | tail -10`
Expected: BUILD FAILURE — `cannot find 'MarkdownFormatting' in scope`.

- [ ] **Step 3: Implement**

Create `SocialMediaManager/Logic/MarkdownFormatting.swift`:

```swift
//
//  MarkdownFormatting.swift
//  SocialMediaManager
//
//  Created by D on 2026-12-08.
//
//  Pure markdown-convention insertion for the compose editor (spec 6b §2).
//  Plain-text semantics: all six platforms render captions as plain text.
//

import Foundation

enum MarkdownMarker {
    case bold, italic, list, link
}

enum MarkdownFormatting {
    /// Insert a marker at `selection` (or end of `text`); returns new text + the selection
    /// the UI should apply (cursor/word INSIDE the inserted placeholder so the user can
    /// type over it). Ranges are NSString/UTF-16 based.
    static func insertMarker(
        _ marker: MarkdownMarker, into text: String, selection: NSRange?
    ) -> (text: String, selection: NSRange) {
        let nsText = text as NSString
        let insertAt = max(0, min(selection?.location ?? nsText.length, nsText.length))
        let selLength = selection?.length ?? 0

        switch marker {
        case .bold:
            return wrap(nsText, insertAt: insertAt, selLength: selLength, marker: "**", placeholder: "bold")
        case .italic:
            return wrap(nsText, insertAt: insertAt, selLength: selLength, marker: "*", placeholder: "italic")
        case .list:
            // Prefix the current line of the insertion point.
            let lineStart = nsText.lineRange(for: NSRange(location: insertAt, length: 0)).location
            let newText = nsText.replacingCharacters(
                in: NSRange(location: lineStart, length: 0), with: "- ") as String
            let shifted = NSRange(location: insertAt + 2, length: selLength)
            return (newText, shifted)
        case .link:
            let newText = nsText.replacingCharacters(
                in: NSRange(location: insertAt, length: selLength), with: "[link](url)") as String
            return (newText, NSRange(location: insertAt + 1, length: 4))
        }
    }

    /// Wrap (or placeholder-insert) `marker` around the selection.
    private static func wrap(
        _ nsText: NSString, insertAt: Int, selLength: Int, marker: String, placeholder: String
    ) -> (text: String, selection: NSRange) {
        if selLength > 0 {
            let range = NSRange(location: insertAt, length: selLength)
            let selected = nsText.substring(with: range)
            let newText = nsText.replacingCharacters(in: range, with: "\(marker)\(selected)\(marker)") as String
            return (newText, NSRange(location: insertAt + (marker as NSString).length, length: selLength))
        }
        let newText = nsText.replacingCharacters(
            in: NSRange(location: insertAt, length: 0), with: "\(marker)\(placeholder)\(marker)") as String
        return (newText, NSRange(location: insertAt + (marker as NSString).length, length: (placeholder as NSString).length))
    }
}
```

(The code above is the committed shape — semantics are fixed by the tests in Step 1.)

- [ ] **Step 4: Run tests**

Run: the Step 2 command. Expected: all MarkdownFormattingTests PASS.

- [ ] **Step 5: Commit**

```bash
git add SocialMediaManager/Logic/MarkdownFormatting.swift SocialMediaManagerTests/MarkdownFormattingTests.swift
git commit -m "Add pure markdown-marker insertion core with test matrix

Co-Authored-By: Claude Code <noreply@anthropic.com>"
```

---

### Task 2: MarkdownEditor + toolbar + compose integration

**Files:**
- Create: `SocialMediaManager/CustomViews/MarkdownEditor.swift`
- Modify: `SocialMediaManager/Logic/AppStrings.swift` (ContentEditor group)
- Modify: `SocialMediaManager/Posts/PostEntryView.swift` (content field swap, ~line 266)
- Modify: `SocialMediaManagerUITests/PlatformSetupUITests.swift`

**Interfaces:**
- Consumes: Task 1's `MarkdownFormatting.insertMarker` + `MarkdownMarker`.
- Produces: `MarkdownEditor(text: Binding<String>, placeholder: String)` view usable in place of the content TextField; AppStrings.ContentEditor.{bold,italic,list,link}.

- [ ] **Step 1: Write the failing UI tests**

In `PlatformSetupUITests.swift`, add (no Keychain writes needed — default-state tests):

```swift
    @MainActor
    func testContentEditorTypingUpdatesCounter() throws {
        let app = XCUIApplication()
        app.launch()
        app.buttons["Add post"].tap()

        let titleField = app.textFields["Title"]
        XCTAssertTrue(titleField.waitForExistence(timeout: 5))
        titleField.tap()
        titleField.typeText("Editor Probe")

        // The content field is now a UITextView (was a TextField).
        let editor = app.textViews.matching(NSPredicate(format: "identifier CONTAINS 'markdown' OR label CONTAINS 'Post content'")).firstMatch
        let fallback = app.textViews.firstMatch
        let target = editor.exists ? editor : fallback
        XCTAssertTrue(target.waitForExistence(timeout: 5), "no content editor found")
        target.tap()
        target.typeText("Hello")

        // Counter reflects 5 chars (no platforms selected → 4000 limit).
        let counter = app.staticTexts.matching(NSPredicate(format: "label == '5/4000'")).firstMatch
        XCTAssertTrue(counter.waitForExistence(timeout: 3), "counter did not update to 5/4000")
    }

    @MainActor
    func testBoldToolbarInsertsPlaceholder() throws {
        let app = XCUIApplication()
        app.launch()
        app.buttons["Add post"].tap()
        let titleField = app.textFields["Title"]
        XCTAssertTrue(titleField.waitForExistence(timeout: 5))
        titleField.tap()
        titleField.typeText("Toolbar Probe")

        let boldButton = app.buttons["Bold"]
        XCTAssertTrue(boldButton.waitForExistence(timeout: 5), "Bold toolbar button missing")
        boldButton.tap()   // no focus → insert-at-end semantics

        let editor = app.textViews.firstMatch
        XCTAssertTrue(editor.waitForExistence(timeout: 5))
        let value = editor.value as? String ?? ""
        XCTAssertTrue(value.contains("**bold**"), "editor value lacks the bold placeholder: \(value)")
    }
```

(Implementer: identify the editor by an `.accessibilityIdentifier("markdown-editor")` added to the
representable — prefer that over label matching; set it in makeUIView and use it in the tests.
The counter query assumes the no-platforms 4000 limit — verify against the rendered format and
adjust the predicate to the actual label, keeping the assertion strict.)

- [ ] **Step 2: Run to verify failure**

Run: `-only-testing:SocialMediaManagerUITests/PlatformSetupUITests/testContentEditorTypingUpdatesCounter`
Expected: FAIL (current content field is a TextField → `app.textViews` empty, or counter mismatch).

- [ ] **Step 3: AppStrings + MarkdownEditor**

In `AppStrings.swift`:

```swift
    public struct ContentEditor {
        public static let bold = String(localized: "Bold")
        public static let italic = String(localized: "Italic")
        public static let list = String(localized: "List")
        public static let link = String(localized: "Link")
    }
```

Create `SocialMediaManager/CustomViews/MarkdownEditor.swift` — structure (implementer refines
within the spec's constraints; the diff-before-assign rule and insert-at-end semantics are FIXED):

```swift
//  MarkdownEditor — UITextView-backed content editor with a formatting toolbar.
//  Writing Tools attach automatically to UITextView's edit menu (system-provided).
//  macOS fallback: SwiftUI TextEditor (no toolbar selection support; markers apply
//  to the binding's string at end-of-text via the same pure core).

#if canImport(UIKit)
import SwiftUI
import UIKit

struct MarkdownEditor: View {
    @Binding var text: String
    var placeholder: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            EditorRepresentable(text: $text, placeholder: placeholder)
            ToolbarRow(text: $text)
        }
    }
}

private struct EditorRepresentable: UIViewRepresentable {
    @Binding var text: String
    var placeholder: String

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, UITextViewDelegate {
        var parent: EditorRepresentable
        weak var textView: UITextView?
        init(_ parent: EditorRepresentable) { self.parent = parent }

        func textViewDidChange(_ textView: UITextView) {
            if textView.text != parent.text {
                parent.text = textView.text
            }
        }
    }

    func makeUIView(context: Context) -> UITextView {
        let tv = UITextView()
        tv.delegate = context.coordinator
        tv.font = .preferredFont(forTextStyle: .body)
        tv.autocapitalizationType = .sentences
        tv.autocorrectionType = .default
        tv.textContainerInset = .init(top: 8, leading: 4, bottom: 8, trailing: 4)
        tv.accessibilityIdentifier = "markdown-editor"
        tv.text = text
        // Placeholder overlay when empty (UITextView has none): coordinator swaps a
        // UILabel subview on change — implementer may use the standard overlay pattern.
        context.coordinator.textView = tv
        return tv
    }

    func updateUIView(_ uiView: UITextView, context: Context) {
        // Cursor-jump mitigation: assign ONLY when externally different, and clamp the
        // previous selection into the new text's bounds.
        guard uiView.text != text else { return }
        let oldSelection = uiView.selectedRange
        uiView.text = text
        let clamped = min(oldSelection.location, (text as NSString).length)
        uiView.selectedRange = NSRange(location: clamped, length: 0)
    }
}

private struct ToolbarRow: View {
    @Binding var text: String

    var body: some View {
        HStack(spacing: 12) {
            ForEach([MarkdownMarker.bold, .italic, .list, .link], id: \.self) { marker in
                Button {
                    apply(marker)
                } label: {
                    label(for: marker)
                }
                .buttonStyle(.bordered)
                .accessibilityLabel(accessibilityLabel(for: marker))
            }
            Spacer()
        }
    }

    private func apply(_ marker: MarkdownMarker) {
        // Selection-aware insertion through the shared UITextView (find it via the
        // editor's accessibilityIdentifier in the key window, OR hoist the coordinator:
        // implementer's choice — REQUIRED behavior: use the CURRENT selection when the
        // editor is focused, else insert at end; then set text + selectedRange and push
        // the new text to the binding.
        let result = MarkdownFormatting.insertMarker(marker, into: text, selection: currentSelection())
        text = result.text
        applySelection(result.selection)
    }
    // currentSelection()/applySelection()/label(for:)/accessibilityLabel(for:) —
    // implementer completes with the focused-UITextView lookup or a hoisted
    // ObservableObject coordinator. Symbol labels: "B" (bold, semibold), "I" (italic),
    // "list.bullet" SF Symbol, "link" SF Symbol.
}
#else
import SwiftUI

/// macOS fallback (no Writing Tools claimed; toolbar omitted — markers available via
/// no UI in v1 for macOS; documented in the spec).
struct MarkdownEditor: View {
    @Binding var text: String
    var placeholder: String

    var body: some View {
        TextEditor(text: $text)
            .frame(minHeight: 120)
    }
}
#endif
```

(The toolbar's focused-textView lookup is the one genuinely open mechanic in the skeleton; the
ObservableObject-coordinator hoist is the sanctioned approach if identifier lookup proves flaky.
Record the choice. Everything else above is the committed shape.)

- [ ] **Step 4: Integrate into PostEntryView**

Replace the content field (~line 266):

```swift
            MarkdownEditor(text: $content, placeholder: AppStrings.PostEntry.contentPlaceholder)
                 .padding(.top, 12)
```

(Keep `.roundedBorder`-equivalent styling INSIDE the representable if cheap — a border on the
container; the counter Text below is UNTOUCHED. The subview's `$content` binding already exists.)

- [ ] **Step 5: Verify**

1. `-only-testing:SocialMediaManagerUITests/PlatformSetupUITests/testContentEditorTypingUpdatesCounter` → PASS.
2. `-only-testing:SocialMediaManagerUITests/PlatformSetupUITests/testBoldToolbarInsertsPlaceholder` → PASS.
3. Full PlatformSetupUITests class → green (existing 8 tests unaffected; draft/timestamp flows
   don't type into the content field… testTimestampEditableInDetail types a TITLE only — verify
   its title-field query still matches; if the editor's accessibilityIdentifier collides with any
   query, adjust the NEW identifier, not the tests).
4. Unit suite `-only-testing:SocialMediaManagerTests` → green (MarkdownFormattingTests included).
5. macOS build: `xcodebuild build -scheme SocialMediaManager -destination 'platform=macOS,arch=arm64' -derivedDataPath build/DerivedData-mac 2>&1 | grep -E "error:|BUILD" | tail -3` → BUILD SUCCEEDED (TextEditor fallback compiles).
6. Screenshot: compose screen on the iPhone simulator — toolbar placement + editor border acceptable at compact width; record.

- [ ] **Step 6: Commit**

```bash
git add SocialMediaManager/CustomViews/MarkdownEditor.swift SocialMediaManager/Logic/AppStrings.swift SocialMediaManager/Posts/PostEntryView.swift SocialMediaManagerUITests/PlatformSetupUITests.swift
git commit -m "Add UITextView-backed editor with Writing Tools and formatting toolbar

Co-Authored-By: Claude Code <noreply@anthropic.com>"
```

---

### Task 3: Full verification, PR, and merge (pre-approved)

**Files:**
- Modify: `docs/ROADMAP.md`

- [ ] **Step 1: Full suites on BOTH destinations**

```bash
mkdir -p /Users/df/git/SocialMediaManager/.superpowers/sdd/2026-12-08-post-ux-6b
xcodebuild test -scheme SocialMediaManager -destination 'platform=iOS Simulator,id=58D35A7C-9456-4C9A-94D0-EF40EDA747BB' > /Users/df/git/SocialMediaManager/.superpowers/sdd/2026-12-08-post-ux-6b/full-suite-iphone.log 2>&1
xcodebuild test -scheme SocialMediaManager -destination 'platform=iOS Simulator,id=506BEC3B-40A8-469D-B242-AE88A11DFC75' -only-testing:SocialMediaManagerUITests > /Users/df/git/SocialMediaManager/.superpowers/sdd/2026-12-08-post-ux-6b/full-suite-ipad.log 2>&1
grep -cE "Test case .*passed" /Users/df/git/SocialMediaManager/.superpowers/sdd/2026-12-08-post-ux-6b/full-suite-*.log
grep -E "Test case .*failed|TEST FAILED|TEST SUCCEEDED" /Users/df/git/SocialMediaManager/.superpowers/sdd/2026-12-08-post-ux-6b/full-suite-*.log | head
```

(Sequential; background if >10min.) Expected: both `TEST SUCCEEDED`, 0 failures (iPhone ~220+
passed / 4 skipped; iPad ~20). Flake rule applies.

- [ ] **Step 2: ROADMAP**

Mark increment 6b complete (PR #, date); requests 11–12 rows ✅; note that increment 6 (UX track)
is then COMPLETE except the accessibility/HIG pass (future candidate) — update the program list.

- [ ] **Step 3: Push, PR, merge**

```bash
git push -u origin feature/post-ux-6b
gh pr create --base main --head feature/post-ux-6b \
  --title "Post UX 6b: Writing Tools editor + formatting toolbar (requests 11–12)" \
  --body "$(cat <<'EOF'
## What

Second half of increment 6 — completes ROADMAP requests 11–12 per `docs/superpowers/specs/2026-12-08-post-ux-6b-editor-design.md`.

- **Writing Tools (request 12)**: the compose content field is now a `UITextView`-backed `MarkdownEditor`; the system Writing Tools menu (Proofread/Rewrite/Compose/Summarize) attaches automatically. macOS keeps a `TextEditor` fallback so the multiplatform build stays green (no Writing Tools claimed there).
- **Formatting toolbar (request 11)**: Bold/Italic/List/Link buttons insert markdown conventions as PLAIN TEXT at the cursor (or end) via a pure, unit-tested `MarkdownFormatting.insertMarker` core — storage stays `content: String`; all six platforms render plain text.
- Character-limit behavior unchanged (counter + red overflow; insertions count; overflow allowed-and-shown per spec decision 4).
- Cursor-jump mitigation: updateUIView assigns only on external difference; selection clamped.

## Testing

- New unit tests: 7-case insertMarker matrix (wrap/at-end/list/link/empty/overflow).
- New UI tests: editor typing → counter updates; Bold button → `**bold**` in the editor value.
- iPhone full suite: <N> passed / 4 skipped / 0 failed. iPad UI target: <M> / 0. macOS build green (TextEditor fallback).

## Manual verification pending

1. Writing Tools menu presence/behavior on a real device (system menu — not headless-testable).
2. Toolbar UX with hardware keyboard on iPad.
3. macOS TextEditor fallback smoke (build-verified only).

Spec: `docs/superpowers/specs/2026-12-08-post-ux-6b-editor-design.md`
Plan: `docs/superpowers/plans/2026-12-08-post-ux-6b-editor.md`

🤖 Generated with [Claude Code](https://claude.com/claude-code)
EOF
)"
gh pr merge <n> --merge --repo svastrum/SocialMediaManager
```

Replace `<N>`/`<M>`/`<n>` with real values. Merge WITHOUT waiting (standing pre-approval), then sync main, delete the branch locally+remotely, restore any stashed deletions, fix the ROADMAP merge status on main, and report.

- [ ] **Step 4: Report** — PR URL, merge commit, suite numbers, markers. Stop.
# Post UX 6b — editor (Writing Tools + formatting) — design spec

**Date:** 2026-12-08
**Context:** Increment 6b of the App Store prep program (ROADMAP requests 11–12; the 6a/6b split
was a user decision). The 6b direction was approved in the increment-6 design presentation:
UITextView-backed editor (Writing Tools come free), storage stays plain String, markdown-convention
formatting toolbar, character limits preserved. This spec pins the implementation-level decisions.

## Context

The compose content field is `TextField(AppStrings.PostEntry.contentPlaceholder, text: $content,
axis: .vertical)` (PostEntryView) with a `characterCount/characterLimit` caption below it.
SwiftUI `TextField` does NOT expose Writing Tools; `UITextView` does (system edit menu, automatic).
The app now builds for iOS/iPadOS AND macOS (increment 4) — any UIKit-based editor needs a
non-UIKit fallback to keep the macOS build green. Six platforms render post content as plain text
(no WYSIWYG surface exists in-app or in the publish paths).

## Goals

1. **Request 12 — Writing Tools**: the content editor is a `UITextView` wrapper so the system
   Writing Tools menu (Proofread, Rewrite, Compose, Summarize…) appears automatically.
2. **Request 11 — formatting controls**: a small toolbar inserting markdown-convention markers
   (bold `**`, italic `*`, list `- `, link `[]()`) as PLAIN TEXT at the cursor (or end).
3. Character-limit behavior preserved exactly (counter, red overflow, per-platform minimum).
4. macOS build stays green (TextEditor fallback; no Mac UX claims in this increment).

## Non-goals

- Rich/attributed text storage (model stays `content: String`; no RTF/HTML).
- WYSIWYG markdown rendering anywhere (publish paths send the string as-is; platforms decide).
- Per-platform markup transformation on publish (e.g., stripping markdown for plain-text platforms).
- Title-field changes; Mac editor UX; custom undo (system UITextView undo suffices).
- Scheduled publishing, drafts, etc. (shipped in 6a).

## Design

### 1. Editor wrapper (`MarkdownEditor`)

New `CustomViews/MarkdownEditor.swift`:

```swift
#if canImport(UIKit)
import UIKit
// UIViewRepresentable wrapping UITextView, bound to a String binding:
// - coordinator UITextViewDelegate sends the current text to the binding on editing changes
// - updateUIView: assign text ONLY when it differs from the UITextView's current text
//   (the classic cursor-jump mitigation — never rewrite while the user types)
// - font: matches the current TextField(.vertical) appearance closely enough to be familiar
//   (.body, allowsVerticalEditing not applicable; scrollEnabled true, grows via container)
#else
// TextEditor binding fallback (macOS build stays green; no Writing Tools claimed there)
#endif
```

Writing Tools require NO extra code — the system attaches them to UITextView's edit menu.
(Verified behavior on device is a manual marker; headless tests can't invoke the menu.)

### 2. Formatting toolbar

Four buttons under (or beside) the editor: **B** (`**bold**` insert), **I** (`*italic*`),
**• List** (`- ` line prefix), **Link** (`[link](url)` placeholder). Behavior:

- Pure, unit-testable core: `static func insertMarker(_ kind: Marker, into text: String, selection: NSRange?) -> (text: String, selection: NSRange)` — bold/italic WRAP the selection (or insert `**bold**` / `*italic*` placeholder with the cursor inside the markers); list prefixes the current line; link inserts `[link](url)` with the cursor in the `link` word. No selection → insert at end.
- The representable applies the returned text+selection to the UITextView (selecting the result so
  the user can type over placeholders).
- Toolbar buttons are disabled while the editor has no focus? NO — always enabled; no-focus means
  insert-at-end (deterministic and testable).

### 3. Limits & strings

- `characterCount`/`characterLimit` and the red-overflow display are UNCHANGED (toolbar insertions
  count toward the limit; overflow is allowed and shown red — the existing honest UX).
- New AppStrings group `ContentEditor`: accessibility labels for the four buttons
  ("Bold", "Italic", "List", "Link") — visible labels are the symbols (B, I, •, 🔗-ish SF Symbol
  or text), labels carry the names.

### 4. Platform fallback

`#if canImport(UIKit)` → MarkdownEditor (UITextView); `#else` → SwiftUI `TextEditor` (same
binding, no toolbar? — the toolbar's pure function still applies to the binding's String; the
fallback path applies insertMarker results to the binding directly). macOS gets functional
formatting without Writing Tools; documented as such.

### 5. Testing

- **Unit (TDD)**: `insertMarker` matrix — wrap selection (bold/italic), insert-at-end (no
  selection), list line-prefix (mid-text and at-start), link placeholder + selection placement,
  empty text, and limit-overflow insertion (marker still inserts; counter logic untouched).
- **UI**: content editor exists (query as textView), typing updates the character counter, tapping
  a toolbar button appends the marker to the text view's value (no-focus → end-insertion makes
  this deterministic).
- **Manual markers**: Writing Tools menu presence/behavior on a real iPad/iPhone; toolbar UX with
  hardware keyboard on iPad; macOS TextEditor fallback smoke.

## Decisions log

1. **2026-12-08 — Plain-String storage, markdown conventions as "formatting"** (approved in the
   increment-6 design presentation). *Why:* all six platforms render plain text; attributed
   storage would need per-platform conversion for zero display benefit. *Cost if wrong:* users
   wanting true rich text get a future increment with conversion logic.
2. **2026-12-08 — UITextView wrapper for iOS/iPadOS; TextEditor fallback for macOS.** *Why:*
   Writing Tools are the request; the wrapper is the only way to get them; the fallback keeps the
   multiplatform build green without Mac UX scope. *Cost if wrong:* macOS editor lacks Writing
   Tools (documented).
3. **2026-12-08 — Insert-at-end when no selection.** *Why:* deterministic, testable, and matches
   user expectation when tapping a toolbar button with an unfocused editor. *Cost if wrong:* none
   meaningful.
4. **2026-12-08 — Overflow allowed, shown red (existing behavior).** *Why:* blocking insertions
   mid-word is hostile; the counter already communicates limits per platform. *Cost if wrong:*
   users can exceed a platform's limit and discover it at publish failure (honest, pre-existing).

## Open items / to verify at implementation

1. The exact UIKit↔SwiftUI binding sync that avoids cursor jumps (updateUIView diffing) — verify
   with real typing in the UI test (type a character string, assert counter + value).
2. Toolbar placement on compact widths (four small buttons; row under the editor, not in the
   toolbar bar) — screenshot check.
3. Writing Tools presence on a physical device (manual marker; simulator shows the edit menu only
   with text selected — verify via UI test selecting all and screenshotting the edit menu IF
   reachable headlessly; otherwise marker).
4. Whether `TextEditor` (macOS fallback) compiles cleanly under the current deployment targets —
   build check on the macOS destination.

## References

- `docs/ROADMAP.md` (requests 11–12; increment 6b)
- Increment 6a: `docs/superpowers/specs/2026-12-07-post-ux-6a-timestamps-drafts-design.md` (PR #14)
- Existing code: `Posts/PostEntryView.swift` (content field + counter), `Posts/PostEntryViewModel.swift`
  (characterCount/characterLimit), increment 4's PlatformImage `#if canImport(UIKit)` pattern
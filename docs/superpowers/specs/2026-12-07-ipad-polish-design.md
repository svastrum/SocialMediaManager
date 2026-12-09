# iPad polish — design spec

**Date:** 2026-12-07
**Context:** App Store prep program, increment 3 of `docs/ROADMAP.md`. The app declares
`TARGETED_DEVICE_FAMILY = "1,2"` but ships iPhone-centric layouts; App Review and the
universal/Mac increment both expect a credible iPad experience.

## Context

Current structure (surveyed 2026-12-07): `SocialMediaManagerApp` runs `WindowGroup { PostsView }`;
`PostsView` is a `NavigationStack` with a hexagon grid (fixed `HexagonLayout` sizes, standard 200 pt),
toolbar buttons presenting Settings and Create as full sheets, and `NavigationLink` pushes to
`PostDetailView`. `SettingsView` is a `NavigationStack` + `Form` in a sheet with a per-platform help
sheet. Nothing adapts to regular width.

## Goals

1. HIG-idiomatic iPad navigation: posts grid as the sidebar column, post detail in the trailing
   column (user-approved: `NavigationSplitView`).
2. Adaptive layouts: grid columns scale with width; detail content stays readable on wide screens.
3. Compact (iPhone) behavior preserved exactly — one code path, adaptive by construction.
4. Minimal iPad keyboard shortcuts for the two toolbar actions.
5. iPad UI-test coverage: an iPad simulator destination with a small layout suite.

## Non-goals

- Mac/Catalyst work (increment 4), new features, publishing-logic changes.
- Redesigning the hexagon identity or adding search/list views.
- Landscape-specific layouts beyond what adaptive columns give for free.
- Pointer/hover polish beyond cheap wins.

## Design

### 1. Navigation

`PostsView` becomes a two-column `NavigationSplitView { sidebar } detail: { ... }`:

- **Sidebar:** the posts grid. Primary mechanism: a `List(selection: $selectedPost)` whose rows are
  the hexagon tiles (custom row content, plain/sidebar list style) — selection-driven detail is the
  documented pattern that behaves correctly at BOTH widths (regular: detail column; compact:
  automatic push). Fallback if the List wrapper fights the hexagon visuals: `NavigationLink(value:)`
  tiles with `.navigationDestination(for:)` — placement must be prototype-verified at both width
  classes (open item below).
- **Detail:** `PostDetailView(post:)` for the selection, else a placeholder ("Select a post" with a
  key icon, reusing the empty-state styling conventions of `PostEntryView`'s no-platforms state).
- **Deletion:** deleting the selected post (from detail or wherever) clears the selection —
  `PostDeletion` already owns the delete flow; selection state resets to nil.
- **Settings/Create/Help** remain sheets (see §2).

### 2. Sheets on iPad

Verify first, change only if needed: iPadOS presents SwiftUI `.sheet` content as a centered
form-style panel by default. If screenshots confirm acceptable presentation, this section is a
no-op; if a sheet presents edge-to-edge, add `.presentationDetents([.medium, .large])` or the
form-sheet presentation as appropriate. Decision recorded with screenshots at implementation.

### 3. Layout adaptation

- Grid: `LazyVGrid` with **adaptive** columns (`GridItem(.adaptive(minimum: ~240))`) replacing any
  fixed single-column assumption; hexagon tiles scale within the column width. `HexagonLayout`
  sizes become width-relative where they are currently hardcoded (standard 200 pt stays the compact
  default).
- `PostDetailView`: content constrained to a ~600 pt max width, centered, for readability on 13"
  screens; media stack inherits the same constraint.
- Tap targets grow with tiles automatically (the hexagon IS the target).

### 4. Keyboard shortcuts

`.keyboardShortcut` on the existing toolbar buttons: ⌘N (new post), ⌘, (Settings). No others —
there is no search or other persistent action. Pointer/hover affordances only if a one-liner
(`.hoverEffect` or a scale/brightness on hover) lands cleanly; otherwise skip.

### 5. Verification

- **Unit tests:** unchanged surface stays green (no publishing/model changes).
- **New iPad UI suite:** an iPad Pro simulator (available: iPad Pro 13-inch M4 class devices on
  iOS 26.x runtimes; exact uqid chosen at implementation — open item) running: launch → grid
  visible → tap/select a post → detail column shows the post → Settings sheet opens → Create sheet
  opens. The existing iPhone UI suites stay on the iPhone destination, unchanged.
- **Manual check:** `simctl io screenshot` on both an iPad and the iPhone simulator for the three
  main states (grid, detail, settings) — headless environment has no Simulator GUI, so screenshots
  are the visual record.
- Full suite (unit + both UI destinations) green before merge, per standing pre-approval.

### 6. Error handling & edge cases

- No posts: sidebar shows the existing empty state; detail shows the placeholder.
- Selection referencing a deleted post: cleared on delete (§1).
- Orientation/size changes: selection persists; column visibility adapts (split view handles it).

## Decisions log

1. **2026-12-07 — NavigationSplitView over adaptive-stack-only** (user decision). *Why:*
   HIG-idiomatic; collapses to the current iPhone flow automatically. *Cost if wrong:* sidebar
   List wrapper may need the fallback mechanism (§1).
2. **2026-12-07 — Selection-driven List sidebar as primary mechanism.** *Why:* the only pattern
   documented to drive the detail column correctly at both width classes with custom tile content.
   *Cost if wrong:* fallback to NavigationLink(value:) placement, prototype-verified.
3. **2026-12-07 — Sheets: verify-default-first.** *Why:* iPadOS already presents sheets as
   centered panels; forcing detents without need is speculative. *Cost if wrong:* one extra
   presentation modifier later.
4. **2026-12-07 — Minimal shortcuts (⌘N, ⌘,).** *Why:* matches the two toolbar actions; YAGNI.
   *Cost if wrong:* users add more later.

## Open items / to verify at implementation

- Prototype-check the §1 mechanism (List(selection:) with hexagon rows) at BOTH width classes
  before committing to it; fallback per the decision log.
- iPad simulator uqid + runtime for the new UI suite (choose from `simctl list devices available`;
  record in the plan).
- Adaptive column minimum (~240 pt) — tune against iPad 11" vs 13" screenshots.
- Whether iPad `.sheet` default presentation needs any modifier (§2 verify-first).

## References

- `docs/ROADMAP.md` (increment 3 of the App Store prep program)
- Existing code: `Posts/PostsView.swift`, `Posts/PostDetailView.swift`, `CustomViews/SettingsView.swift`,
  `CustomViews/HexagonLayout.swift`, `CustomViews/HexagonView.swift`, `SocialMediaManagerApp.swift`
- Prior increments: `docs/superpowers/specs/2026-12-06-file-backed-media-design.md` (PR #10),
  increment 2 (PR #11, no spec — bounded)
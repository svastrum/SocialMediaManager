//
//  PlatformSetupUITests.swift
//  SocialMediaManagerUITests
//
//  Created by D on 2026-12-06.
//
//  End-to-end verification of:
//  - platform list filtering by configured credentials (post creation)
//  - per-platform setup help buttons (Settings)
//

import XCTest

final class PlatformSetupUITests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    /// Blanks the Telegram credential fields (whitespace counts as unconfigured),
    /// leaving the app on the posts screen. Keeps tests independent of Keychain state.
    @MainActor
    private func clearTelegramCredentials(in app: XCUIApplication) {
        app.buttons["Settings"].tap()
        let botToken = app.secureTextFields["Bot Token"]
        scrollUntil(botToken.exists, in: app)
        XCTAssertTrue(botToken.waitForExistence(timeout: 5))
        clearField(app.secureTextFields["Bot Token"], in: app)
        clearField(app.textFields["Chat ID"], in: app)
        app.buttons["Save"].tap()
    }

    /// Blanks every platform's REQUIRED credential fields so no platform counts as configured
    /// (whitespace-only values are unconfigured). Fields are listed in Settings form order and
    /// scrolled into view one at a time. The ambiguous "Access Token" label (shared by the
    /// TikTok and X sections) is skipped: blanking each platform's other required fields
    /// already breaks its configured-AND, so the duplicate label is never needed. Instagram's
    /// "Client Token" and the S3 fields are optional extras and likewise skipped.
    @MainActor
    private func clearAllCredentials(in app: XCUIApplication) {
        app.buttons["Settings"].tap()
        let fields: [(XCUIApplication) -> XCUIElement] = [
            { $0.textFields["Google OAuth Client ID"] },    // YouTube: oauthClientId
            { $0.secureTextFields["Page Access Token"] },   // Facebook: accessToken
            { $0.textFields["App ID"] },                    // Instagram: apiKey
            { $0.secureTextFields["User Access Token"] },   // Instagram: accessToken
            { $0.secureTextFields["Bot Token"] },           // Telegram: apiKey
            { $0.textFields["Chat ID"] },                   // Telegram: chatId
            { $0.secureTextFields["Client Key"] },          // TikTok: apiKey
            { $0.secureTextFields["Client Secret"] },       // TikTok: clientSecret
            { $0.secureTextFields["API Key"] },             // X: apiKey
            { $0.secureTextFields["API Key Secret"] },      // X: apiSecret
            { $0.secureTextFields["Access Token Secret"] }, // X: accessSecret
        ]
        for field in fields {
            let element = field(app)
            scrollUntil(element.exists, in: app)
            if element.waitForExistence(timeout: 2) {
                clearField(element, in: app)
            }
        }
        app.buttons["Save"].tap()
    }

    /// The Settings form virtualizes off-screen rows; swipe until the target materializes.
    @MainActor
    private func scrollUntil(_ exists: @autoclosure () -> Bool, in app: XCUIApplication) {
        for _ in 0..<10 where !exists() {
            app.swipeUp()
            Thread.sleep(forTimeInterval: 0.3)
        }
    }

    @MainActor
    private func clearField(_ field: XCUIElement, in app: XCUIApplication) {
        field.tap()
        field.press(forDuration: 0.5)
        let selectAll = app.menuItems["Select All"]
        if selectAll.waitForExistence(timeout: 2) {
            selectAll.tap()
        }
        // Whitespace-only values are treated as unconfigured, so this always resets.
        field.typeText(" ")
    }

    @MainActor
    func testPostEntryShowsEmptyStateWhenNoPlatformsConfigured() throws {
        let app = XCUIApplication()
        app.launch()

        // Clear ALL platforms, not just Telegram: a polluted keychain (any platform
        // configured) would otherwise break the empty-state assertion.
        clearAllCredentials(in: app)

        app.buttons["Add post"].tap()

        XCTAssertTrue(app.staticTexts["No platforms configured"].waitForExistence(timeout: 5))
        let labeledSwitches = app.switches.allElementsBoundByIndex.filter { !$0.label.isEmpty }
        XCTAssertEqual(labeledSwitches.count, 0, "No platform toggles should be shown without configured credentials")
    }

    @MainActor
    func testPostEntryShowsOnlyConfiguredPlatforms() throws {
        let app = XCUIApplication()
        app.launch()

        // Start from a known-clean keychain: blank every platform's credentials first,
        // so pre-existing state can't leak into the "only Telegram" assertion.
        clearAllCredentials(in: app)

        // Configure Telegram (bot token + chat ID) through Settings.
        app.buttons["Settings"].tap()
        let botTokenField = app.secureTextFields["Bot Token"]
        scrollUntil(botTokenField.exists, in: app)
        XCTAssertTrue(botTokenField.waitForExistence(timeout: 5))
        botTokenField.tap()
        botTokenField.typeText("test-bot-token")
        let chatIdField = app.textFields["Chat ID"]
        chatIdField.tap()
        chatIdField.typeText("123456")
        app.buttons["Save"].tap()

        // Post creation should now offer only Telegram.
        app.buttons["Add post"].tap()
        XCTAssertTrue(app.switches["Telegram"].waitForExistence(timeout: 5))
        // A SwiftUI Toggle is exposed as two switch elements (labeled row + inner control),
        // so compare only the labeled ones.
        let labeledSwitches = app.switches.allElementsBoundByIndex.filter { !$0.label.isEmpty }.map(\.label)
        XCTAssertEqual(labeledSwitches, ["Telegram"], "Only the configured platform should be listed, got: \(labeledSwitches)")
    }

    /// Regression guard for the 2026-12-08 flake: a foreign credential left in the keychain
    /// (the stubbed-refresh tests' default write-back polluted apiKey_YouTube on a shared
    /// clone) used to break the filter tests' "no platforms configured" premise. Seeds a
    /// foreign credential through Settings, then proves clearAllCredentials neutralizes it.
    @MainActor
    func testEmptyStateHoldsAfterForeignCredentialSeeded() throws {
        let app = XCUIApplication()
        app.launch()

        // Seed a foreign credential (Facebook) the way a polluted keychain would carry it.
        app.buttons["Settings"].tap()
        let tokenField = app.secureTextFields["Page Access Token"]
        scrollUntil(tokenField.exists, in: app)
        XCTAssertTrue(tokenField.waitForExistence(timeout: 5))
        tokenField.tap()
        tokenField.typeText("foreign-page-token")
        app.buttons["Save"].tap()

        // The hardened clear-all must neutralize the seeded credential.
        clearAllCredentials(in: app)

        app.buttons["Add post"].tap()
        XCTAssertTrue(app.staticTexts["No platforms configured"].waitForExistence(timeout: 5),
                      "clearAllCredentials must neutralize a seeded foreign credential")
        let labeledSwitches = app.switches.allElementsBoundByIndex.filter { !$0.label.isEmpty }
        XCTAssertEqual(labeledSwitches.count, 0)
    }

    @MainActor
    func testSaveDraftWithoutPlatforms() throws {
        let app = XCUIApplication()
        app.launch()

        // Ensure NO platforms are configured (blank Telegram like the empty-state test).
        clearTelegramCredentials(in: app)

        app.buttons["Add post"].tap()
        let titleField = app.textFields["Title"]
        XCTAssertTrue(titleField.waitForExistence(timeout: 5))
        titleField.tap()
        titleField.typeText("My Draft")

        // "Post" stays disabled without platforms; "Save as Draft" is enabled.
        XCTAssertTrue(app.buttons["Post"].exists)
        XCTAssertFalse(app.buttons["Post"].isEnabled, "Post should stay disabled without platforms")
        let draftButton = app.buttons["Save as Draft"]
        XCTAssertTrue(draftButton.waitForExistence(timeout: 3), "Save as Draft missing")
        draftButton.tap()

        // Back on the posts screen: the draft hexagon shows its badge.
        let badge = app.staticTexts["Draft"]
        XCTAssertTrue(badge.waitForExistence(timeout: 5), "Draft badge not shown")
        let draftTitle = app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'My Draft'")).firstMatch
        XCTAssertTrue(draftTitle.exists, "Draft post title not visible")
    }

    @MainActor
    func testEditAndPublishUpdatesDraftInPlace() throws {
        let app = XCUIApplication()
        app.launch()

        // 1) Configure Telegram FIRST — canPost requires a configured platform, and the
        //    platform list comes from Keychain state (mirror the sibling test's setup).
        app.buttons["Settings"].tap()
        let botToken = app.secureTextFields["Bot Token"]
        scrollUntil(botToken.exists, in: app)
        XCTAssertTrue(botToken.waitForExistence(timeout: 5))
        botToken.tap()
        botToken.typeText("test-bot-token")
        let chatIdField = app.textFields["Chat ID"]
        chatIdField.tap()
        chatIdField.typeText("123456")
        app.buttons["Save"].tap()

        // 2) Create a draft (no platforms selected).
        app.buttons["Add post"].tap()
        let titleField = app.textFields["Title"]
        XCTAssertTrue(titleField.waitForExistence(timeout: 5))
        titleField.tap()
        titleField.typeText("InPlace Draft")
        app.buttons["Save as Draft"].tap()
        XCTAssertTrue(app.staticTexts["Draft"].waitForExistence(timeout: 5))

        // 3) Open the draft's detail; Edit & Publish appears for drafts only.
        // PostHexagonView aggregates itself into one accessibility element, which XCUITest
        // reports as not hittable — coordinate-tap the largest label-matching element
        // (the iPadPolishUITests pattern); the touch lands at the hexagon's center.
        let candidates = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS 'InPlace Draft'"))
            .allElementsBoundByIndex
        guard let tile = candidates.max(by: {
            $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height
        }) else {
            XCTFail("No element labelled 'InPlace Draft' in the grid")
            return
        }
        tile.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        let editButton = app.buttons["Edit & Publish"]
        XCTAssertTrue(editButton.waitForExistence(timeout: 5), "Edit & Publish missing on draft detail")
        editButton.tap()

        // 4) Compose opens PREFILLED (edit mode).
        let prefilledTitle = app.textFields["Title"]
        XCTAssertTrue(prefilledTitle.waitForExistence(timeout: 5))
        XCTAssertEqual(prefilledTitle.value as? String, "InPlace Draft", "compose not prefilled")

        // 5) Select Telegram (the draft had none) and attempt publish — fake credentials
        //    make it FAIL, which is fine: the attempt must clear the draft flag (decision 4).
        let telegramToggle = app.switches["Telegram"]
        XCTAssertTrue(telegramToggle.waitForExistence(timeout: 5))
        telegramToggle.tap()
        app.buttons["Post"].tap()
        // Flake hardening (2026-12-09 gate): the failure alert is GUARANTEED with
        // fake credentials, so assert it instead of silently skipping — a late
        // alert raced the Cancel tap below. 15s covers parallel-load publish latency.
        let ok = app.buttons["OK"]
        XCTAssertTrue(ok.waitForExistence(timeout: 15), "publish failure alert missing")
        ok.tap()
        // Failure keeps the sheet open; cancel out. The toolbar Cancel is .disabled
        // while isLoading, and isLoading clears only AFTER the failure alert is
        // presented (iPadPolish seedOnePost documents this) — tapping a disabled
        // Cancel is a silent no-op, which surfaced as "Discard confirmation
        // missing" under parallel load. Wait for enablement before tapping. The
        // toolbar Cancel opens the "Discard Post" confirmationDialog, which has
        // its OWN "Cancel" — so match "Discard" by exact label (the dialog title
        // is a staticText, not a button).
        let cancel = app.buttons["Cancel"]
        for _ in 0..<20 where !cancel.isEnabled {
            Thread.sleep(forTimeInterval: 0.5)
        }
        XCTAssertTrue(cancel.waitForExistence(timeout: 5), "compose Cancel missing after failure")
        cancel.tap()
        let discard = app.buttons.matching(NSPredicate(format: "label == 'Discard'")).firstMatch
        XCTAssertTrue(discard.waitForExistence(timeout: 5), "Discard confirmation missing")
        discard.tap()

        // 6) Badge gone (attempt cleared isDraft); title appears exactly once
        //    (in-place update — no duplicate post). Relaunch first: the collapsed split
        //    view keeps the detail pane (title as navigationTitle) on-hierarchy, which
        //    would double-count the title and make the badge check vacuous.
        app.terminate()
        app.launch()
        XCTAssertFalse(app.staticTexts["Draft"].waitForExistence(timeout: 2),
                       "draft badge survived a publish attempt")
        let titles = app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'InPlace Draft'"))
        XCTAssertEqual(titles.count, 1, "expected exactly one post (in-place update), got \(titles.count)")
    }

    @MainActor
    func testTimestampEditableInDetail() throws {
        let app = XCUIApplication()
        app.launch()

        // Deterministic seed: Save-as-Draft needs no platforms and no network, so the test
        // never depends on store contents.
        app.buttons["Add post"].tap()
        let titleField = app.textFields["Title"]
        XCTAssertTrue(titleField.waitForExistence(timeout: 5))
        titleField.tap()
        titleField.typeText("Timestamp Probe")
        app.buttons["Save as Draft"].tap()
        XCTAssertTrue(app.staticTexts["Draft"].waitForExistence(timeout: 5))

        // Open the seeded draft's detail. PostHexagonView aggregates into one accessibility
        // element XCUITest reports as not hittable, so coordinate-tap the largest
        // label-matching element (Task 3 pattern); the collapsed iPhone split view then
        // shows the detail pane.
        let candidates = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS 'Timestamp Probe'"))
            .allElementsBoundByIndex
        guard let tile = candidates.max(by: {
            $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height
        }) else {
            XCTFail("No element labelled 'Timestamp Probe' in the grid")
            return
        }
        tile.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()

        // The detail shows the post's date (Text(date, style: .date), e.g. "December 7,
        // 2026" — the pre-fix RED run found it via `label CONTAINS '20'`). Post-fix the date
        // is the label of a plain Button, and the required accessibilityLabel
        // (timestampEditLabel, "Change post date") subsumes the rendered date text, so the
        // date is no longer a separate static text. Pre-fix there is no such button (the date
        // is static text), so this assertion is RED before the fix.
        let dateButton = app.buttons["Change post date"]
        XCTAssertTrue(dateButton.waitForExistence(timeout: 5), "timestamp edit button not found in detail")
        dateButton.tap()

        let picker = app.datePickers.firstMatch
        XCTAssertTrue(picker.waitForExistence(timeout: 3), "DatePicker did not appear")
    }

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
        let editor = app.textViews["markdown-editor"]
        XCTAssertTrue(editor.waitForExistence(timeout: 5), "no content editor found")
        editor.tap()
        editor.typeText("Hello")

        // Counter reflects 5 chars (no platforms selected → 4000 limit). Audit A7: the
        // counter now carries an explicit VoiceOver label ("5 of 4,000 characters",
        // grouped like the visible "5/4,000" text); XCUITest reports the accessibility
        // label, so the probe matches that instead of the visible string.
        let counter = app.staticTexts.matching(NSPredicate(format: "label == '5 of 4,000 characters'")).firstMatch
        XCTAssertTrue(counter.waitForExistence(timeout: 3), "counter did not update to 5 of 4,000 characters")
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

        let editor = app.textViews["markdown-editor"]
        XCTAssertTrue(editor.waitForExistence(timeout: 5))
        let value = editor.value as? String ?? ""
        XCTAssertTrue(value.contains("**bold**"), "editor value lacks the bold placeholder: \(value)")
    }

    /// 6b polish (review finding): the v1 editor was fixed at ≥120pt with internal
    /// scrolling; the pre-6b TextField(.vertical) grew with content. The editor should
    /// grow — type enough lines to exceed the floor and assert the frame grew.
    func testContentEditorGrowsWithContent() throws {
        let app = XCUIApplication()
        app.launch()
        app.buttons["Add post"].tap()

        let editor = app.textViews["markdown-editor"]
        XCTAssertTrue(editor.waitForExistence(timeout: 5), "no content editor found")
        let initialHeight = editor.frame.height

        editor.tap()
        editor.typeText(String(repeating: "Line\n", count: 10))

        // Growth is async (intrinsicContentSize → SwiftUI relayout); poll briefly.
        var grew = false
        for _ in 0..<20 {
            if editor.frame.height > initialHeight + 40 { grew = true; break }
            Thread.sleep(forTimeInterval: 0.25)
        }
        XCTAssertTrue(grew, "editor did not grow with content: \(initialHeight) → \(editor.frame.height)")
    }

    /// Accessibility Phase 1 (audit findings A1/A3-1/A4): every interactive element on the
    /// compose screen must carry a non-empty accessible label for VoiceOver. The RED state
    /// catches the unlabeled markdown editor and (depending on how XCUITest exposes it) the
    /// unlabeled PhotosPicker; the retry/remove-media buttons live on states this fresh
    /// compose doesn't reach and are covered by code review + the manual VO pass marker.
    func testComposeScreenInteractiveElementsAreLabeled() throws {
        let app = XCUIApplication()
        app.launch()
        app.buttons["Add post"].tap()
        let titleField = app.textFields["Title"]
        XCTAssertTrue(titleField.waitForExistence(timeout: 5))

        func describe(_ element: XCUIElement) -> String {
            let id = element.identifier.isEmpty ? "no-id" : element.identifier
            return "\(id) \(Int(element.frame.width))x\(Int(element.frame.height))"
        }
        var unlabeled: [String] = []
        for button in app.buttons.allElementsBoundByIndex where button.label.isEmpty {
            unlabeled.append("button(\(describe(button)))")
        }
        for textView in app.textViews.allElementsBoundByIndex where textView.label.isEmpty {
            unlabeled.append("textView(\(describe(textView)))")
        }
        XCTAssertTrue(unlabeled.isEmpty,
                      "Unlabeled interactive elements on compose: \(unlabeled)")
    }

    @MainActor
    func testSettingsShowsYouTubeOAuthControls() throws {
        let app = XCUIApplication()
        app.launch()

        app.buttons["Settings"].tap()

        // YouTube is the first Settings section, so its fields are visible at launch.
        let clientIdField = app.textFields["Google OAuth Client ID"]
        XCTAssertTrue(clientIdField.waitForExistence(timeout: 5), "Client ID field missing")
        let connectButton = app.buttons["Connect Google Account"]
        let reconnectButton = app.buttons["Reconnect"]
        XCTAssertTrue(connectButton.exists || reconnectButton.exists,
                      "Expected Connect Google Account (or Reconnect when already connected)")
    }

    @MainActor
    func testSettingsHelpButtonOpensSetupInstructions() throws {
        let app = XCUIApplication()
        app.launch()

        app.buttons["Settings"].tap()

        // The Form virtualizes off-screen rows, so only the top sections' help buttons are
        // present at launch. YouTube is the first section; use its sheet.
        let helpButtons = app.buttons.matching(NSPredicate(format: "label == 'Setup instructions'")).allElementsBoundByIndex
        XCTAssertFalse(helpButtons.isEmpty, "Expected visible help buttons, got \(helpButtons.count)")
        helpButtons[0].tap()

        // XCUITest string identifiers are capped at 128 characters; this intro is longer,
        // so match the exact label via a predicate instead of the identifier subscript.
        let introLabel = "YouTube uploads require OAuth 2.0. Create an OAuth client in the Google Cloud Console, paste its ID below, and connect your Google account."
        let intro = app.staticTexts.matching(NSPredicate(format: "label == %@", introLabel)).firstMatch
        XCTAssertTrue(intro.waitForExistence(timeout: 5),
                      "Help sheet intro missing; visible texts: \(app.staticTexts.allElementsBoundByIndex.prefix(15).map(\.label))")
        XCTAssertTrue(app.buttons["Done"].exists, "Done button missing")
        // A SwiftUI Link styled as a button is exposed with the button trait.
        XCTAssertTrue(app.buttons["Open Google Cloud Console"].exists || app.links["Open Google Cloud Console"].exists,
                      "Portal link missing")
    }

    /// Accessibility audit A2 sweep: every credential field in Settings must carry an
    /// explicit accessible name (they were placeholder-only — VoiceOver announced an
    /// empty label on the onboarding gate). The Form virtualizes off-screen rows, so
    /// scroll the whole form and scan at every stop; any field with an empty label
    /// anywhere fails the sweep.
    @MainActor
    func testSettingsFieldsAllHaveAccessibleLabels() throws {
        let app = XCUIApplication()
        app.launch()
        app.buttons["Settings"].tap()
        XCTAssertTrue(app.textFields.firstMatch.waitForExistence(timeout: 5), "no Settings field materialized")

        var unlabeled: [String] = []
        for _ in 0..<16 {
            for field in app.textFields.allElementsBoundByIndex where field.label.isEmpty {
                unlabeled.append("textField(placeholder: \(field.placeholderValue))")
            }
            for field in app.secureTextFields.allElementsBoundByIndex where field.label.isEmpty {
                unlabeled.append("secureField(placeholder: \(field.placeholderValue))")
            }
            app.swipeUp()
            Thread.sleep(forTimeInterval: 0.25)
        }
        XCTAssertTrue(unlabeled.isEmpty, "Unlabeled Settings fields: \(unlabeled)")
    }

    /// Accessibility audit A8: interactive controls must meet the 44×44pt HIG
    /// minimum. Reachable headlessly: the formatting toolbar (compose) and the
    /// per-section help buttons (Settings). The disclosure chevron and Select All
    /// need configured platforms, and the media remove chip needs seeded media —
    /// manual markers cover those three.
    @MainActor
    func testTouchTargetsMeet44ptMinimum() throws {
        let app = XCUIApplication()
        app.launch()

        // Settings help button — one per section header, several materialize at
        // once (the form virtualizes), so take the first match.
        app.buttons["Settings"].tap()
        let helpButton = app.buttons["Setup instructions"].firstMatch
        XCTAssertTrue(helpButton.waitForExistence(timeout: 5), "help button missing")
        XCTAssertGreaterThanOrEqual(helpButton.frame.width, 44, "help button width \(helpButton.frame.width) < 44")
        XCTAssertGreaterThanOrEqual(helpButton.frame.height, 44, "help button height \(helpButton.frame.height) < 44")
        app.buttons["Cancel"].tap()

        // Formatting toolbar buttons on compose.
        app.buttons["Add post"].tap()
        for name in ["Bold", "Italic", "List", "Link"] {
            let button = app.buttons[name]
            XCTAssertTrue(button.waitForExistence(timeout: 5), "\(name) button missing")
            XCTAssertGreaterThanOrEqual(button.frame.width, 44, "\(name) width \(button.frame.width) < 44")
            XCTAssertGreaterThanOrEqual(button.frame.height, 44, "\(name) height \(button.frame.height) < 44")
        }
    }

    /// Accessibility audit A14: help-sheet steps must announce as combined
    /// "Step N: …" elements — not a stray number circle followed by the text.
    @MainActor
    func testHelpStepsAreCombinedStepElements() throws {
        let app = XCUIApplication()
        app.launch()
        app.buttons["Settings"].tap()
        let helpButtons = app.buttons.matching(NSPredicate(format: "label == 'Setup instructions'")).allElementsBoundByIndex
        XCTAssertFalse(helpButtons.isEmpty, "Expected visible help buttons")
        helpButtons[0].tap()

        let introLabel = "YouTube uploads require OAuth 2.0. Create an OAuth client in the Google Cloud Console, paste its ID below, and connect your Google account."
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label == %@", introLabel)).firstMatch.waitForExistence(timeout: 5),
                      "Help sheet intro missing")

        // .any: a combined HStack element may surface as a type other than staticText.
        let step1 = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label BEGINSWITH 'Step 1:'")).firstMatch
        XCTAssertTrue(step1.waitForExistence(timeout: 3), "no combined 'Step 1:' element in the help sheet")

        // No stray number elements anywhere in the sheet — the regex catches any
        // 1–2-digit label, not just the first two steps.
        let strays = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label MATCHES '^[0-9]{1,2}$'")).allElementsBoundByIndex
        XCTAssertTrue(strays.isEmpty, "stray numeric-label elements remain: \(strays.map(\.label))")
    }
}
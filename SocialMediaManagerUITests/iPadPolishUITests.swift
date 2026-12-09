//
//  iPadPolishUITests.swift
//  SocialMediaManagerUITests
//
//  Created by D on 2026-12-07.
//
//  Runs against the iPad destination (see plan Task 1): layout adaptation that
//  only exists at regular width. iPhone suites remain the compact-width gate.
//

import CoreGraphics
import XCTest

final class iPadPolishUITests: XCTestCase {

    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launch()
        // This suite verifies REGULAR-width layout only. On a compact-width (iPhone)
        // destination the split view collapses and these assertions would fail by
        // design — skip instead. Threshold 600pt: smallest iPad (portrait) is 744pt,
        // largest iPhone is 430pt.
        try XCTSkipIf(app.frame.width < 600, "iPad-only suite: skipping on compact width")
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
        // Audit A8's 44pt section headers (and A15's extra section boundary) push
        // lower sections below the initial viewport — scroll until BOTH Telegram
        // fields materialize (adjacent rows share a stop; mirrors PlatformSetupUITests).
        let botToken = app.secureTextFields["Bot Token"]
        let chatID = app.textFields["Chat ID"]
        for _ in 0..<10 where !(botToken.exists && chatID.exists) {
            app.swipeUp()
            Thread.sleep(forTimeInterval: 0.3)
        }
        XCTAssertTrue(botToken.waitForExistence(timeout: 2))
        XCTAssertTrue(chatID.waitForExistence(timeout: 2))
        clearField(botToken)
        clearField(chatID)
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
        // The toolbar Cancel is .disabled while isLoading, and isLoading is only cleared
        // AFTER the failure alert is presented — tapping a disabled Cancel is a no-op,
        // which would leave the sheet open over the grid. Wait for it to enable first.
        let cancelButton = app.buttons["Cancel"]
        for _ in 0..<10 where !cancelButton.isEnabled {
            Thread.sleep(forTimeInterval: 0.5)
        }
        if cancelButton.waitForExistence(timeout: 2) { cancelButton.tap() }
        // Cancel-with-content shows a "Discard Post" confirmation. Tap the destructive
        // "Discard" BY EXACT LABEL: a CONTAINS-predicate firstMatch can pick the dialog's
        // "Cancel" (which only dismisses the dialog), leaving the entry sheet open over
        // the grid and swallowing later taps.
        let discardButton = app.buttons["Discard"]
        if discardButton.waitForExistence(timeout: 2) { discardButton.tap() }
        // The sheet must be gone before the test touches the grid; fail loudly here
        // instead of confusing downstream assertions.
        for _ in 0..<10 where app.textFields["Title"].exists {
            Thread.sleep(forTimeInterval: 0.3)
        }
        XCTAssertFalse(app.textFields["Title"].exists, "Entry sheet did not close after seeding")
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
        // PostHexagonView aggregates itself into one accessibility element
        // (.accessibilityElement(children: .ignore), label = post title, 200x200 frame).
        // XCUITest reports such synthetic elements as "not hittable" (no hit-testable UIView
        // counterpart), so tap the largest label-matching element by COORDINATE instead: the
        // touch lands at the hexagon's center, inside the mask, and activates the
        // NavigationLink row. Assertions below are unchanged.
        let candidates = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS %@", title))
            .allElementsBoundByIndex
        guard let hexagon = candidates.max(by: {
            $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height
        }) else {
            XCTFail("No element labelled '\(title)' in the grid")
            return
        }
        hexagon.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()

        // Detail view shows the post title as its navigation title and the content.
        let detailTitle = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", title)).firstMatch
        XCTAssertTrue(detailTitle.waitForExistence(timeout: 5), "Post title not visible after tap")
        XCTAssertTrue(app.buttons["Delete"].waitForExistence(timeout: 5), "Detail view Delete button missing")

        // Split-view gate (Task 2): in a NavigationSplitView the sidebar toolbar
        // persists after selecting a post; a full-screen push (stack UI) replaces
        // the toolbar, hiding "Add post". This assertion is RED on the stack UI
        // and must flip GREEN after the NavigationSplitView conversion.
        XCTAssertTrue(
            app.buttons["Add post"].waitForExistence(timeout: 5),
            "Sidebar toolbar lost after selecting a post — split view not active (full-screen push?)"
        )

        // Delete → placeholder (Task 2b): the pre-existing SwiftData crash on
        // deleting a post with publication state was fixed; this now proves the
        // full flow — Delete → confirmation → post gone → placeholder returns.
        app.buttons["Delete"].tap()
        let confirmDelete = app.buttons["Delete Post"]
        XCTAssertTrue(confirmDelete.waitForExistence(timeout: 5), "Delete confirmation alert missing")
        confirmDelete.tap()

        // The app must survive the delete (regression: EXC_BAD_ACCESS in
        // SwiftData cascade traversal, pre-Task-2b) and the detail column must
        // fall back to the "Select a post" placeholder after the @Query requery.
        let placeholder = app.staticTexts["Select a post"]
        XCTAssertTrue(placeholder.waitForExistence(timeout: 5),
                      "Placeholder did not return after deleting the selected post")
        XCTAssertFalse(app.buttons["Delete"].exists,
                       "Detail view still showing after deletion")
    }

    @MainActor
    func testSettingsSheetOpens() throws {
        app.buttons["Settings"].tap()
        // The field is no longer visible at launch after A8's taller section
        // headers — scroll until it materializes, then assert (the sheet opening
        // is what this test proves; the former at-launch assumption was fragile).
        let botToken = app.secureTextFields["Bot Token"]
        for _ in 0..<10 where !botToken.exists {
            app.swipeUp()
            Thread.sleep(forTimeInterval: 0.3)
        }
        XCTAssertTrue(botToken.waitForExistence(timeout: 2))
    }

    @MainActor
    func testCreateSheetOpens() throws {
        app.buttons["Add post"].tap()
        XCTAssertTrue(app.buttons["Cancel"].waitForExistence(timeout: 5) || app.buttons["Post"].exists)
    }
}
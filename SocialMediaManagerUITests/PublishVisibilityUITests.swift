//
//  PublishVisibilityUITests.swift
//  SocialMediaManagerUITests
//
//  Created by D on 2026-12-06.
//

import XCTest

// An extension of PlatformSetupUITests rather than its own class on purpose: XCTest runs
// separate classes in parallel against the same simulator, and both suites write the shared
// Keychain. Same class = serialized tests = no keychain races.
extension PlatformSetupUITests {

    @MainActor
    func testTikTokVisibilityPanelAppearsAndPersistsChoice() throws {
        let app = XCUIApplication()
        app.launch()

        // Configure TikTok through Settings. The form virtualizes off-screen sections, so
        // scroll until the TikTok fields exist. Labels "Client Key"/"Client Secret" are
        // unique; "Access Token" also matches the X section, so take the first match
        // (sections render in allCases order, TikTok before X).
        app.buttons["Settings"].tap()
        // The Settings form is not exposed as a Table on iOS 26; swipe the app element.
        // SecureFields expose their placeholder via placeholderValue (label/identifier are
        // empty), so subscript queries like secureTextFields["Client Key"] work while
        // label-based predicates do not.
        let clientKey = app.secureTextFields["Client Key"]
        for _ in 0..<6 where !clientKey.exists {
            app.swipeUp()
            _ = clientKey.waitForExistence(timeout: 0.3)
        }
        XCTAssertTrue(clientKey.waitForExistence(timeout: 3))
        type(into: clientKey, text: "ck", app: app)
        type(into: app.secureTextFields["Client Secret"], text: "cs", app: app)
        // allCases order is (..., x, tikTok): the X section renders ABOVE TikTok, so the
        // first "Access Token" match is X's. TikTok is the last section — take the last.
        // The form virtualizes, so scroll+retry until the field is in the hierarchy.
        var accessTokens: [XCUIElement] = []
        for _ in 0..<4 {
            accessTokens = app.secureTextFields.allElementsBoundByIndex
                .filter { $0.placeholderValue == "Access Token" }
            if !accessTokens.isEmpty { break }
            app.swipeUp()
            Thread.sleep(forTimeInterval: 0.5)
        }
        XCTAssertFalse(accessTokens.isEmpty, "no Access Token field found")
        type(into: accessTokens.last!, text: "at", app: app)
        app.buttons["Save"].tap()
        XCTAssertTrue(app.buttons["Add post"].waitForExistence(timeout: 5),
                      "Settings did not dismiss after Save")

        app.buttons["Add post"].tap()
        let sheetOpen = app.staticTexts["No platforms configured"].waitForExistence(timeout: 3)
            || app.switches.firstMatch.waitForExistence(timeout: 3)
        XCTAssertTrue(sheetOpen, "post entry sheet did not open")
        let tikTokToggle = app.switches["TikTok"]
        let tikTokOffered = tikTokToggle.waitForExistence(timeout: 5)
        // A SwiftUI Toggle exposes two switch elements (labeled row + unlabeled control).
        let offered = app.switches.allElementsBoundByIndex.filter { !$0.label.isEmpty }.map(\.label)
        XCTAssertTrue(tikTokOffered, "TikTok not offered — offered: \(offered)")
        tikTokToggle.tap()

        // Disclosure affordance exists for TikTok only (only publisher declaring support).
        let optionsButtons = app.buttons.matching(
            NSPredicate(format: "label == 'Post options'")).allElementsBoundByIndex
        XCTAssertEqual(optionsButtons.count, 1, "Only TikTok declares option support")
        optionsButtons[0].tap()

        // Open the visibility menu (its label shows the effective default) and pick Friends.
        let menuLabel = app.buttons["Public"]
        XCTAssertTrue(menuLabel.waitForExistence(timeout: 3))
        menuLabel.tap()
        let friends = app.buttons["Friends"]
        XCTAssertTrue(friends.waitForExistence(timeout: 3))
        friends.tap()

        // Collapsed summary reflects the choice.
        XCTAssertTrue(app.staticTexts["Friends"].waitForExistence(timeout: 3))
    }

    /// Scrolls a field above the keyboard before tapping: a tap on a keyboard-covered
    /// field lands on the keyboard and the text never arrives.
    @MainActor
    private func type(into field: XCUIElement, text: String, app: XCUIApplication) {
        for _ in 0..<4 where field.frame.midY > 480 {
            app.swipeUp()
            _ = field.waitForExistence(timeout: 0.2)
        }
        // Let scroll deceleration settle: tapping a moving field lands the tap elsewhere
        // and the typed text never arrives.
        Thread.sleep(forTimeInterval: 0.5)
        field.tap()
        field.typeText(text)
    }
}
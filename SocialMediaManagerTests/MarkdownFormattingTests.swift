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

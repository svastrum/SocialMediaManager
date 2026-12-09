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
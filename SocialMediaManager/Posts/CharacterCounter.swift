//
//  CharacterCounter.swift
//  SocialMediaManager
//
//  Created by D on 2026-12-08.
//

import Foundation

/// Pure evaluation of the compose character counter (accessibility audit A7):
/// overflow is signalled explicitly — a visible marker plus a VoiceOver label —
/// instead of by color alone. Overflow stays allowed; the Post button is NOT
/// gated (6b spec decision 4, kept per user decision 2026-12-08).
enum CharacterCounter {
    static func isOverLimit(count: Int, limit: Int) -> Bool {
        count > limit
    }

    /// VoiceOver name for the counter. Numbers are grouped like the visible
    /// "5/4,000" text (LocalizedStringKey interpolation groups integers).
    static func voiceOverLabel(count: Int, limit: Int) -> String {
        let formattedCount = count.formatted()
        let formattedLimit = limit.formatted()
        if isOverLimit(count: count, limit: limit) {
            return String(format: AppStrings.PostEntry.counterOverLimit, formattedCount, formattedLimit)
        }
        return String(format: AppStrings.PostEntry.counterWithinLimit, formattedCount, formattedLimit)
    }
}
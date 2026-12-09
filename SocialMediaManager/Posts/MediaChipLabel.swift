//
//  MediaChipLabel.swift
//  SocialMediaManager
//
//  Created by D on 2026-12-09.
//

import Foundation

/// VoiceOver name for a media chip in the compose strip (audit A3-3): announces
/// the chip's position so the remove button's target is unambiguous.
enum MediaChipLabel {
    static func text(for type: MediaItem.MediaType, index: Int, total: Int) -> String {
        switch type {
        case .image:
            return String(format: AppStrings.PostEntry.photoChip, index + 1, total)
        case .video:
            return String(format: AppStrings.PostEntry.videoChip, index + 1, total)
        }
    }
}
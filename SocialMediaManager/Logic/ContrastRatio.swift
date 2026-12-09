//
//  ContrastRatio.swift
//  SocialMediaManager
//
//  Created by D on 2026-12-09.
//

import Foundation

/// Brand colors as plain sRGB tuples (audit A9). These values are the source of
/// truth pinned by ContrastRatioTests; the asset catalog mirrors them
/// (Ember.colorset = ember, EmberDark.colorset = emberDark).
enum BrandPalette {
    /// sRGB 0xFE7D00 — bright accent: hexagon borders, icons. NOT a text
    /// background: white on it is ~2.6:1 (the audited A9 failure).
    static let ember = (red: 254.0, green: 125.0, blue: 0.0)
    /// sRGB 0xB35400 — derived darker ember for text backgrounds: ≈5:1 with
    /// white, above the 4.5:1 AA floor (audit A9).
    static let emberDark = (red: 179.0, green: 84.0, blue: 0.0)
    static let white = (red: 255.0, green: 255.0, blue: 255.0)
    static let black = (red: 0.0, green: 0.0, blue: 0.0)
}

/// WCAG 2.1 relative-luminance contrast ratio (pure; unit-tested).
enum ContrastRatio {
    static func ratio(
        _ a: (red: Double, green: Double, blue: Double),
        _ b: (red: Double, green: Double, blue: Double)
    ) -> Double {
        let lighter = max(luminance(a), luminance(b))
        let darker = min(luminance(a), luminance(b))
        return (lighter + 0.05) / (darker + 0.05)
    }

    static func luminance(_ c: (red: Double, green: Double, blue: Double)) -> Double {
        0.2126 * linear(c.red) + 0.7152 * linear(c.green) + 0.0722 * linear(c.blue)
    }

    private static func linear(_ channel: Double) -> Double {
        let v = channel / 255.0
        return v <= 0.03928 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4)
    }
}
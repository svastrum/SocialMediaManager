//
//  PlatformImage.swift
//  SocialMediaManager
//
//  Created by D on 2026-12-07.
//
//  Minimal UIKit/AppKit image bridge so media views compile on both platforms
//  without changing iOS behavior.
//

import SwiftUI

#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

#if canImport(UIKit)
typealias PlatformImage = UIImage
#else
typealias PlatformImage = NSImage
#endif

enum PlatformImageLoader {
    static func contentsOfFile(_ path: String) -> PlatformImage? {
        #if canImport(UIKit)
        return UIImage(contentsOfFile: path)
        #else
        return NSImage(contentsOfFile: path)
        #endif
    }

    static func cgImage(_ cgImage: CGImage) -> PlatformImage? {
        #if canImport(UIKit)
        return UIImage(cgImage: cgImage)
        #else
        return NSImage(cgImage: cgImage, size: .zero)
        #endif
    }
}

/// Platform-neutral image renderer: `Image(uiImage:)` on UIKit platforms,
/// `Image(nsImage:)` on macOS. `scaledToFill`/`scaledToFit` are shorthands
/// for `aspectRatio(contentMode:)`, so iOS rendering is unchanged.
struct PlatformImageView: View {
    private let image: PlatformImage
    private let contentMode: ContentMode

    init(_ image: PlatformImage, contentMode: ContentMode = .fill) {
        self.image = image
        self.contentMode = contentMode
    }

    var body: some View {
        platformImage
            .resizable()
            .aspectRatio(contentMode: contentMode)
    }

    private var platformImage: Image {
        #if canImport(UIKit)
        Image(uiImage: image)
        #else
        Image(nsImage: image)
        #endif
    }
}
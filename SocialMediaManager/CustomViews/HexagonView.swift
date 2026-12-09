//
//  HexagonView.swift
//  SocialMediaManager
//
//  Created by D on 2025-11-16.
//

import SwiftUI

struct HexagonView<Content: View>: View {
    private let borderWidth = 2.0
    var borderColor: Color = .ember
    var layout: HexagonLayout = .standard

    var size: CGFloat = 350
    var post: SocialMediaPost? = nil

    @ViewBuilder var content: () -> Content

    /// File-backed background for the first image attachment (nil when missing or legacy).
    private var backgroundImage: PlatformImage? {
        guard let item = post?.mediaItems.first(where: { $0.type == .image }) else { return nil }
        return MediaStore.shared.url(for: item.filename).flatMap { PlatformImageLoader.contentsOfFile($0.path) }
    }

     var body: some View {
        ZStack {
            if let background = backgroundImage {
                PlatformImageView(background, contentMode: .fill)
                     .accessibilityHidden(true)
             }
            Color.blue
                 .opacity(0.1)

            content()
                 .frame(width: layout.size, height: layout.size)
         }
        .mask {
            Image(systemName: "hexagon.fill")
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(
                    width: layout.size - borderWidth,
                    height: layout.size - borderWidth
                )

        }
        .background {
            Image(systemName: "hexagon")
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: layout.size, height: layout.size)
                .foregroundStyle(borderColor)
        }
        .frame(width: layout.size, height: layout.size)
    }
}

#Preview {
    HexagonView(post: SocialMediaPost.textOnlySample) {
        Text(SocialMediaPost.textOnlySample.title)
            .foregroundStyle(Color.ember)
    }
    .sampleDataContainer()
}

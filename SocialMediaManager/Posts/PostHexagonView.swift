//
//  PostHexagonView.swift
//  SocialMediaManager
//
//  Created by D on 2025-11-16.
//

import SwiftUI

struct PostHexagonView: View {
    var post: SocialMediaPost
    var layout: HexagonLayout = .standard

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        HexagonView(layout: layout, post: post) {
            hexagonContent()
         }
         .accessibilityElement(children: .ignore)
         .accessibilityLabel(post.title)
         .accessibilityValue(
            Text("\(post.isDraft ? AppStrings.PostDraft.badge + ". " : "")\(post.content), \(post.timestamp.formatted(date: .long, time: .omitted))")
         )
         .accessibilityHint("Double tap to view post details.")
         .accessibilityAddTraits(.isButton)
    }

    private func hexagonContent() -> some View {
        ZStack(alignment: .bottom) {
            if showImage {
                Color.clear
                contentStack()
                     .frame(maxWidth: .infinity)
                     .padding(.top, 8)
                     .background {
                         // Audit A10: with Reduce Transparency, materials flatten to
                         // even less separation — swap in a solid scrim that keeps the
                         // white tile text readable over arbitrary photos.
                         if reduceTransparency {
                             Color.black.opacity(0.45)
                         } else {
                             Rectangle().fill(.ultraThinMaterial)
                         }
                     }
            } else {
                Color.emberDark   // audit A9: white text needs ≥4.5:1 (ember is ~2.6:1)
                contentStack()
                     .frame(height: layout.size * 0.80)
            }

            Text(
                post.timestamp.formatted(
                    .dateTime
                        .month(.abbreviated).day()
                )
            )
            .font(.footnote)
            .padding(.bottom, layout.size * 0.08)
            .frame(maxWidth: layout.size / 3)
            .frame(maxHeight: layout.timestampHeight)

            if post.isDraft {
                Text(AppStrings.PostDraft.badge)
                    .font(.caption2.weight(.semibold))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    // Audit A10: solid scrim — guarantees badge contrast over any photo.
                    .background(Capsule().fill(Color.black.opacity(0.55)))
                    .padding(.top, layout.size * 0.10)
                    .frame(maxHeight: .infinity, alignment: .top)
            }
        }
        .foregroundStyle(.white)
    }

    private func contentStack() -> some View {
        VStack(alignment: .leading) {
            Text(post.title)
                 .font(layout.titleFont)
            if !post.content.isEmpty, !showImage {
                Text(post.content)
                     .font(layout.bodyFont)
             }
         }
         .frame(maxWidth: layout.size * 0.80)
         .frame(maxHeight: layout.size * (showImage ? 0.70 : 0.50))
         .padding(.bottom, layout.size * layout.textBottomPadding)
         .fixedSize(horizontal: false, vertical: true)
    }

    private var showImage: Bool {
        post.mediaItems.contains { $0.type == .image && $0.filename != nil }
         }
    }

#Preview {
    ScrollView {
        PostHexagonView(post: SocialMediaPost.textOnlySample)
        PostHexagonView(post: SocialMediaPost.textOnlySample, layout: .large)
        PostHexagonView(post: SocialMediaPost.noContentSample)
        PostHexagonView(post: SocialMediaPost.noContentSample, layout: .large)
        PostHexagonView(post: SocialMediaPost.sample)
        PostHexagonView(post: SocialMediaPost.sample, layout: .large)
     }
}

//
//  PostListRowView.swift
//  SocialMediaManager
//
//  Created by D on 2026-12-08.
//

import SwiftUI

/// Accessibility audit A6: the standard labeled list row shown instead of hexagon
/// tiles at large Dynamic Type sizes (user decision 2026-12-08), where the tiles
/// clip/occlude. Title + date + draft badge; List selection semantics unchanged
/// (the row keeps its `.tag(post.id)` in PostsView).
struct PostListRowView: View {
    var post: SocialMediaPost

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(post.title)
                    .font(.headline)
                if post.isDraft {
                    Text(AppStrings.PostDraft.badge)
                        .font(.caption2.weight(.semibold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(Color.black.opacity(0.55)))   // audit A10: solid scrim, matches hexagon badge
                }
            }
            Text(post.timestamp.formatted(date: .long, time: .omitted))
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }
}

/// Layout threshold for the post list (pure + unit-tested: PostListLayoutTests).
enum PostListLayout {
    /// Standard rows replace hexagons at .accessibility3 and above.
    static func usesListRows(for size: DynamicTypeSize) -> Bool {
        size >= .accessibility3
    }
}
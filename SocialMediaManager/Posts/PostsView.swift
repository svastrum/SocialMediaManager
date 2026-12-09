//
//  PostsView.swift
//  SocialMediaManager
//
//  Created by D on 2025-11-16.
//

import SwiftData
import SwiftUI

struct PostsView: View {
     @State private var showCreatePost = false
     @State private var showSettings = false
    /// Set when a draft's detail requests Edit & Publish (Task 3): the compose
    /// sheet opens prefilled with this post and updates it in place.
     @State private var editingPost: SocialMediaPost?

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

     @Query(sort: \SocialMediaPost.timestamp)
    private var posts: [SocialMediaPost]

    /// SocialMediaPost declares `public var id: UUID` — UUID is the selection key
    /// (Identifiable.ID), NOT persistentModelID.
    @State private var selectedPostID: UUID?

    var body: some View {
        NavigationSplitView {
            List(selection: $selectedPostID) {
                ForEach(posts) { post in
                    if PostListLayout.usesListRows(for: dynamicTypeSize) {
                        // Audit A6: standard labeled rows at large Dynamic Type sizes,
                        // where the hexagon tiles clip/occlude (user decision 2026-12-08).
                        PostListRowView(post: post)
                            .tag(post.id)
                    } else {
                        PostHexagonView(post: post)
                            .tag(post.id)
                            .listRowInsets(EdgeInsets(top: 8, leading: 8, bottom: 8, trailing: 8))
                            .listRowBackground(Color.clear)
                    }
                }
            }
            .listStyle(.plain)
            .task {
                MediaOrphanSweeper.sweepIfNeeded(modelContext: modelContext)
            }
            .overlay {
                if posts.isEmpty {
                    ContentUnavailableView {
                        Label(
                            AppStrings.PostsView.noPostsTitle,
                            systemImage: "exclamationmark.circle.fill"
                        )
                    } description: {
                        Text(AppStrings.PostsView.noPostsMessage)
                    }
                }
            }
            .navigationTitle(AppStrings.PostsView.navigationTitle)
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button("Add post", systemImage: "plus") {
                        showCreatePost = true
                    }
                    .keyboardShortcut("n", modifiers: .command)
                }
                ToolbarItem(placement: .primaryAction) {
                    Button("Settings", systemImage: "gear") {
                        showSettings = true
                    }
                    .keyboardShortcut(",", modifiers: .command)
                }
            }
        } detail: {
            if let selectedPost {
                PostDetailView(post: selectedPost, onEditPublish: { post in
                    editingPost = post
                    showCreatePost = true
                })
            } else {
                ContentUnavailableView {
                    Label(AppStrings.PostsView.selectPostTitle, systemImage: "sidebar.left")
                } description: {
                    Text(AppStrings.PostsView.selectPostMessage)
                }
            }
        }
        .sheet(isPresented: $showSettings) {
            SettingsView()
        }
        .sheet(isPresented: $showCreatePost) {
            NavigationStack {
                PostEntryView(editing: editingPost)
            }
        }
        .onChange(of: showCreatePost) { _, isPresented in
            if !isPresented { editingPost = nil }
        }
    }

    /// ID-based selection resolved against the query: deleting the selected post
    /// (or any requery) falls back to the placeholder automatically.
    private var selectedPost: SocialMediaPost? {
        guard let selectedPostID else { return nil }
        return posts.first { $0.id == selectedPostID }
    }
}

#Preview {
    PostsView()
          .sampleDataContainer()
}
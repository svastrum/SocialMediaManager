//
//  PostDetailView.swift
//  SocialMediaManager
//
//  Created by D on 2025-11-16.
//

import AVKit
import os
import SwiftData
import SwiftUI
#if os(macOS)
import AppKit
#endif

private let _postDetailLogger = Logger(subsystem: "com.socialmediamanager", category: "PostDetailView")

struct PostDetailView: View {
    var post: SocialMediaPost
    /// Set for drafts (Task 3): hands the post to compose in edit-and-publish mode.
    /// Optional so existing callers/Previews are unaffected.
    var onEditPublish: ((SocialMediaPost) -> Void)? = nil
    @State private var showConfirmation = false
    @State private var showDatePicker = false
    @State private var retryingPlatform: SocialPlatform?
    @State private var showRetryAlert = false
    @State private var retryError: String = ""

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                contentStack
                publicationStatusSection
              }
            // Leading alignment: the VStack sizes to its text's natural width, so the
            // frame's default center alignment would float short content mid-column.
            .frame(maxWidth: 600, alignment: .leading)
            .frame(maxWidth: .infinity)   // center the constrained column
          }
          .padding()
          .navigationTitle(post.title)
          .toolbar {
            ToolbarItem(placement: .destructiveAction) {
                Button("Delete", systemImage: "trash") {
                    showConfirmation = true
                  }
              }
            ToolbarItem(placement: .primaryAction) {
                if post.isDraft, let onEditPublish {
                    Button(AppStrings.PostDraft.editAndPublishButton) {
                        onEditPublish(post)
                    }
                }
            }
          }
          .alert(
             AppStrings.PostDetail.deleteConfirmationTitle,
             isPresented: $showConfirmation
           ) {
            Button(AppStrings.PostDetail.deleteConfirmationTitle, role: .destructive) {
                do {
                    try PostDeletion.delete(post, context: modelContext)
                    dismiss()
                  } catch {
                    _postDetailLogger.error("Failed to delete post: \(error)")
                  }
              }
            Button("Cancel", role: .cancel) { }
           } message: {
            Text(AppStrings.PostDetail.deleteConfirmationMessage)
          }
          .onChange(of: retryingPlatform) { _, platform in
            if let platform {
                Task {
                    await retryPublish(for: platform)
                  }
              }
           }
          .alert(retryError, isPresented: $showRetryAlert) {
            Button("OK") { retryError = ""; retryingPlatform = nil }
          }
      }

     // MARK: - Content

    private var contentStack: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                showDatePicker.toggle()
            } label: {
                Text(post.timestamp, style: .date)
                      .font(.subheadline)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(AppStrings.PostDraft.timestampEditLabel)
            .accessibilityValue(Text(post.timestamp.formatted(date: .long, time: .shortened)))

            if showDatePicker {
                DatePicker(
                    AppStrings.PostDraft.timestampEditLabel,
                    selection: Binding(
                        get: { post.timestamp },
                        set: { newValue in
                            post.timestamp = newValue
                            do { try modelContext.save() } catch {
                                _postDetailLogger.error("Failed to save timestamp: \(error.localizedDescription, privacy: .public)")
                            }
                        }
                    ),
                    displayedComponents: [.date, .hourAndMinute]
                )
                .datePickerStyle(.compact)
            }

            if !post.content.isEmpty {
                Text(post.content)
                      .textSelection(.enabled)
              }

            if !post.mediaItems.isEmpty {
                PostMediaStack(mediaItems: post.mediaItems)
                      .frame(maxWidth: .infinity, alignment: .leading)
                      .padding(.top, 8)
              }
          }
      }

     // MARK: - Publication Status

    private var publicationStatusSection: some View {
        Group {
            if post.publicationResults.isEmpty {
                Text(AppStrings.PostDetail.noPublications)
                      .foregroundStyle(.secondary)
                      .font(.caption)
                      .padding(.vertical, 8)
              } else {
                PublicationStatusView(
                     publicationResults: post.publicationResults,
                     platformsSummary: platformsSummary,
                     onRetry: { platform in
                         retryingPlatform = platform
                       }
                   )
              }
          }
      }

    private var platformsSummary: String {
        let published = post.publishedPlatforms.map { $0.rawValue }.joined(separator: ", ")
        return "Published to: \(published)"
      }

    private func retryPublish(for platform: SocialPlatform) async {
        guard let credentialData = KeychainHelper.load(key: platform.keychainKey),
              let _ = PlatformCredential.decode(from: credentialData) else {
            retryError = "No credentials found for \(platform.rawValue)"
            showRetryAlert = true
            return
          }

        let publisher = SocialMediaPublisher()
        let results: [PublicationResult]
            do {
                results = try await publisher.publish(post: post)
            } catch {
                retryError = error.localizedDescription
                showRetryAlert = true
                return
            }

        if let result = results.first(where: { $0.platform == platform.rawValue }) {
            if result.status == .failed {
                retryError = result.error.isEmpty ? "Retry failed" : result.error
                showRetryAlert = true
              }
          } else {
            retryError = "Failed to publish to \(platform.rawValue)"
            showRetryAlert = true
          }
      }
}

// MARK: - PublicationStatusView

private struct PublicationStatusView: View {
    let publicationResults: [PublicationResult]
    let platformsSummary: String
    let onRetry: (SocialPlatform) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(AppStrings.PostDetail.publishedSectionHeader)
                  .font(.headline)
            ForEach(publicationResults, id: \.platform) { result in
                 PublicationStatusRow(result: result, onRetry: onRetry)
                      .padding(.horizontal)
                      .padding(.vertical, 4)
               }
               // Audit A13: semantic system background — adapts to light/dark and
               // stays opaque under Reduce Transparency (the fixed white wash read
               // as a gray haze in dark mode).
               .background {
                   #if canImport(UIKit)
                   Color(uiColor: .secondarySystemBackground)
                   #else
                   Color(nsColor: .secondarySystemBackgroundColor)
                   #endif
               }
            Divider()
          }
      }
}

private struct PublicationStatusRow: View {
    let result: PublicationResult
    let onRetry: (SocialPlatform) -> Void

    var body: some View {
        HStack {
            Image(systemName: platformIcon)
                  .foregroundStyle(platformColor)
                  .font(.title3)

            VStack(alignment: .leading, spacing: 4) {
                Text(platformName)
                      .font(.body)
                statusBadge
              }

            Spacer()

            switch result.status {
            case .published:
                if !result.postURL.isEmpty {
                    Button(AppStrings.PostDetail.openLink) {
                        openURL(result.postURL)
                      }
                      .font(.caption)
                      .foregroundStyle(.blue)
                  }
            case .failed:
                if let platform = SocialPlatform(rawValue: result.platform) {
                    Button {
                        onRetry(platform)
                      } label: {
                        Image(systemName: "arrow.clockwise")
                      }
                      .font(.caption)
                      .foregroundStyle(.orange)
                      .accessibilityLabel(AppStrings.PostDetail.retryLabel)
                  }
            case .pending:
                Text(AppStrings.PostDetail.pendingLabel)
                      .font(.caption)
                      .foregroundStyle(.secondary)
              }
          }
      }

    private var platformName: String {
        SocialPlatform(rawValue: result.platform)?.rawValue ?? result.platform
      }

    private var platformIcon: String {
        SocialPlatform(rawValue: result.platform)?.icon ?? "questionmark.circle"
      }

    private var platformColor: Color {
        switch SocialPlatform(rawValue: result.platform) {
        case .facebook: return .blue
        case .instagram: return .purple
        case .x: return .primary
        case .youTube: return .red
        case .tikTok: return .primary
        case .telegram: return .blue
        case .none: return .gray
          }
      }

    private var statusBadge: some View {
        Group {
            switch result.status {
            case .published:
                Label(AppStrings.PostDetail.publishedLabel, systemImage: "checkmark.circle.fill")
                      .labelStyle(.titleOnly)
                      .font(.caption2)
                      .foregroundStyle(.green)
            case .failed:
                Label(AppStrings.PostDetail.failedLabel, systemImage: "xmark.circle.fill")
                      .labelStyle(.titleOnly)
                      .font(.caption2)
                      .foregroundStyle(.red)
            case .pending:
                Text(AppStrings.PostDetail.pendingLabel)
                      .font(.caption2)
                      .foregroundStyle(.gray)
              }
          }
      }

    private func openURL(_ urlString: String) {
        guard let url = URL(string: urlString) else { return }
        #if os(macOS)
        NSWorkspace.shared.open(url)
        #else
        UIApplication.shared.open(url)
        #endif
      }
}

#Preview {
    NavigationStack {
        PostDetailView(post: .textOnlySample)
              .sampleDataContainer()
      }
}

// MARK: - PostMediaStack

private struct PostMediaStack: View {
    let mediaItems: [MediaItem]

    var body: some View {
        LazyVStack {
            ForEach(mediaItems) { mediaItem in
                PostMediaItemView(mediaItem: mediaItem)
                       .frame(maxWidth: .infinity)
                       .frame(maxHeight: 400)
                       .clipShape(.rect(cornerRadius: 16))
                   .padding(.bottom, 4)
               }
           }
      }
}

private struct PostMediaItemView: View {
    let mediaItem: MediaItem

    var body: some View {
        groupedContent
    }

    private var mediaURL: URL? {
        MediaStore.shared.url(for: mediaItem.filename)
    }

    private var groupedContent: some View {
        Group {
            if mediaItem.type == .image {
                if let url = mediaURL, let image = PlatformImageLoader.contentsOfFile(url.path) {
                    PlatformImageView(image, contentMode: .fit)
                } else {
                    Image(systemName: "photo.badge.exclamationmark")
                            .resizable()
                            .scaledToFit()
                            .frame(maxHeight: 150)
                }
            } else if mediaItem.type == .video {
                if let url = mediaURL {
                    VideoPlayer(player: AVPlayer(url: url))
                            .frame(maxHeight: 200)
                } else {
                    Image(systemName: "film.badge.exclamationmark")
                            .resizable()
                            .scaledToFit()
                            .frame(maxHeight: 150)
                }
            } else {
                Image(systemName: "photo.on.rectangle")
                        .resizable()
                        .scaledToFit()
                        .frame(maxHeight: 150)
                        .foregroundStyle(.secondary)
            }
        }
    }
}

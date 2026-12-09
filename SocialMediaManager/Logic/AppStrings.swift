//
//  AppStrings.swift
//  SocialMediaManager
//
//  Created by D on 2025-11-20.
//

import Foundation

public struct AppStrings {
    public struct PostEntry {
        public static let navigationTitle = String(localized: "New Post")
        public static let cancelButton = String(localized: "Cancel")
        public static let discardConfirmationTitle = String(localized: "Discard Post")
        public static let discardConfirmationMessage = String(localized: "Your changes will be lost if you discard this post.")
        public static let discardButton = String(localized: "Discard")
        public static let mediaLoadFailed = String(localized: "Could not attach media")
        public static let addMediaButton = String(localized: "Add photos or videos")
        public static let removeAttachment = String(localized: "Remove attachment")
        public static let removeAttachmentHint = String(localized: "Double tap to remove this photo or video")
        public static let postButton = String(localized: "Post")
        public static let titlePlaceholder = String(localized: "Title")
        public static let contentPlaceholder = String(localized: "Post content")
        public static let publishToSectionHeader = String(localized: "Publish to")
        public static let errorSavingPostTitle = String(localized: "Error Saving Post")
        public static let errorPublishingPostTitle = String(localized: "Error Publishing Post")
        public static let postingProgress = String(localized: "Posting...")
        public static let selectAllButton = String(localized: "Select All")
        public static let deselectAllButton = String(localized: "Deselect All")
        public static let publishingSuccess = String(localized: "Post published successfully")
        public static let publishingPartialSuccess = String(localized: "Published to some platforms, failed on others")
        public static let noPlatformsConfiguredTitle = String(localized: "No platforms configured")
        public static let noPlatformsConfiguredMessage = String(localized: "Add your API keys in Settings to publish to a platform.")
        public static let youTubeShortBadge = String(localized: "→ Short")
        public static let youTubeRegularBadge = String(localized: "→ Video")
        public static let youTubeShortCaption = String(localized: "Vertical %@ → classified as a Short (vertical ≤ 3:00)")
        public static let youTubeRegularCaption = String(localized: "%@ → posts as a regular video")
        public static let videoTooLongWarning = String(localized: "Video %@ exceeds this platform's %@ limit")
        public static let mediaTooLargeWarning = String(localized: "Attachment exceeds this platform's 50 MB limit")
        // Audit A7: explicit counter states — overflow is signalled in text, not color alone.
        public static let counterWithinLimit = String(localized: "%@ of %@ characters")
        public static let counterOverLimit = String(localized: "%@ of %@ characters, over limit")
        // Audit A3-3: media chip VoiceOver names ("Photo 1 of 3").
        public static let photoChip = String(localized: "Photo %lld of %lld")
        public static let videoChip = String(localized: "Video %lld of %lld")
    }

    public struct ContentEditor {
        public static let bold = String(localized: "Bold")
        public static let italic = String(localized: "Italic")
        public static let list = String(localized: "List")
        public static let link = String(localized: "Link")
    }

    public struct PostDraft {
        public static let badge = String(localized: "Draft")
        public static let editAndPublishButton = String(localized: "Edit & Publish")
        public static let saveAsDraftButton = String(localized: "Save as Draft")
        public static let timestampEditLabel = String(localized: "Change post date")
    }

    public struct PostsView {
        public static let navigationTitle = String(localized: "Social posts")
        public static let noPostsTitle = String(localized: "No posts yet!")
        public static let noPostsMessage = String(localized: "Post a note or photo to start filling this space with social posts.")
        public static let selectPostTitle = String(localized: "Select a post")
        public static let selectPostMessage = String(localized: "Choose a post from the list to see its details and publication status.")
    }

    public struct PostDetail {
        public static let deleteConfirmationTitle = String(localized: "Delete Post")
        public static let deleteConfirmationMessage = String(localized: "The post will be permanently deleted.")
        public static let publishedLabel = String(localized: "Published")
        public static let failedLabel = String(localized: "Failed")
        public static let pendingLabel = String(localized: "Pending")
        public static let publishedOn = String(localized: "Published on %@")
        public static let openLink = String(localized: "Open")
        public static let retryLabel = String(localized: "Retry")
        public static let publishedSectionHeader = String(localized: "Publication Status")
        public static let noPublications = String(localized: "No publications yet.")
    }

    public struct Settings {
        public static let navigationTitle = String(localized: "Settings")
        public static let apiKeysSectionHeader = String(localized: "API Keys")
        public static let cancelButton = String(localized: "Cancel")
        public static let saveButton = String(localized: "Save")
        public static let helpButtonLabel = String(localized: "Setup instructions")
        public static let mediaHostingHeader = String(localized: "Media hosting (public URL for Instagram)")
        public static let s3Endpoint = String(localized: "S3 API endpoint")
        public static let s3Region = String(localized: "S3 region")
        public static let s3Bucket = String(localized: "S3 bucket")
        public static let s3AccessKey = String(localized: "S3 access key ID")
        public static let s3SecretKey = String(localized: "S3 secret access key")
        public static let s3PublicBase = String(localized: "S3 public URL base ({key})")
        public static let youtubeClientId = String(localized: "Google OAuth Client ID")
        // Credential field names (audit A2): each is used as BOTH the placeholder and the
        // accessibilityLabel, so VoiceOver announces every field and the existing UI-test
        // subscript queries (which resolved via placeholderValue) keep matching.
        public static let pageAccessToken = String(localized: "Page Access Token")
        public static let appID = String(localized: "App ID")
        public static let clientToken = String(localized: "Client Token")
        public static let userAccessToken = String(localized: "User Access Token")
        public static let botToken = String(localized: "Bot Token")
        public static let chatID = String(localized: "Chat ID")
        public static let clientKey = String(localized: "Client Key")
        public static let clientSecret = String(localized: "Client Secret")
        public static let accessToken = String(localized: "Access Token")
        public static let apiKey = String(localized: "API Key")
        public static let apiKeySecret = String(localized: "API Key Secret")
        public static let accessTokenSecret = String(localized: "Access Token Secret")
        public static let youtubeConnectButton = String(localized: "Connect Google Account")
        public static let youtubeReconnectButton = String(localized: "Reconnect")
        public static let youtubeConnected = String(localized: "Connected")
        public static let youtubeNotConnected = String(localized: "Not connected")
        public static let youtubeClientIdMissing = String(localized: "Enter your Google OAuth Client ID first.")
        public static let youtubeClientIdInvalid = String(localized: "That doesn't look like a Google OAuth client ID (expected format: 123-abc.apps.googleusercontent.com).")
        public static let googleSignInTitle = String(localized: "Google Sign-In")
        public static let hostingIssueTitle = String(localized: "Instagram media hosting")
        public static let hostingIssueIncomplete = String(localized: "Fill in all six media hosting fields, or leave them all empty.")
        public static let hostingIssueTemplate = String(localized: "The public URL base must contain the {key} placeholder.")
        public static let hostingIssueInsecure = String(localized: "Media hosting URLs must use https.")
    }

    public struct PlatformHelp {
        public static let doneButton = String(localized: "Done")
        // Audit A14: combined step-row VoiceOver label.
        public static let stepLabel = String(localized: "Step %lld: %@")
    }

    public struct PlatformOptions {
        public static let visibilityLabel = String(localized: "Visibility")
        public static let visibilityPublic = String(localized: "Public")
        public static let visibilityFriends = String(localized: "Friends")
        public static let visibilityPrivate = String(localized: "Private")
        public static let visibilityUnlisted = String(localized: "Unlisted")
        public static let disclosureLabel = String(localized: "Post options")
        public static let formatLabel = String(localized: "Format")
        public static let formatReel = String(localized: "Reel")
        public static let formatStory = String(localized: "Story")
        public static let formatFeedVideo = String(localized: "Feed video")
        public static let formatAuto = String(localized: "Auto")
    }
}

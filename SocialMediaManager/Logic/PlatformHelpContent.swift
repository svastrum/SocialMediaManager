//
//  PlatformHelpContent.swift
//  SocialMediaManager
//
//  Created by D on 2026-12-06.
//
//  In-app setup instructions for each social platform, shown from Settings.
//  Content verified against current platform documentation as of December 2026:
//  - Instagram Basic Display API was discontinued (December 2024); the current
//    path is "Instagram API with Instagram Login".
//  - X moved to a new Developer Console (console.x.com) with consumption-based pricing.
//  - YouTube video uploads require OAuth 2.0; API keys only access public data.
//  - TikTok apps start in sandbox mode; unaudited apps post privately.

import Foundation

struct PlatformHelpContent {
    let title: String
    let introduction: String
    let steps: [String]
    let note: String?
    let portalURL: URL
    let portalLinkLabel: String
}

extension PlatformHelpContent {

    static func content(for platform: SocialPlatform) -> PlatformHelpContent {
        switch platform {
        case .youTube:
            return youTube
        case .facebook:
            return facebook
        case .instagram:
            return instagram
        case .telegram:
            return telegram
        case .x:
            return x
        case .tikTok:
            return tikTok
        }
    }
}

// MARK: - Per-platform content

private extension PlatformHelpContent {

    static let youTube = PlatformHelpContent(
        title: String(localized: "YouTube"),
        introduction: String(localized: "YouTube uploads require OAuth 2.0. Create an OAuth client in the Google Cloud Console, paste its ID below, and connect your Google account."),
        steps: [
            String(localized: "Open the Google Cloud Console and sign in with your Google account."),
            String(localized: "Create a project (or select an existing one), then go to APIs & Services → Library, search for YouTube Data API v3, and click Enable."),
            String(localized: "Configure the OAuth consent screen: choose External, and add the Google account you will publish with as a test user."),
            String(localized: "Go to APIs & Services → Credentials, click Create Credentials → OAuth client ID, choose application type iOS, and enter the bundle ID com.azona.productivity.SocialMediaManager."),
            String(localized: "Copy the generated client ID (it ends in .apps.googleusercontent.com) into the Google OAuth Client ID field."),
            String(localized: "Tap Connect Google Account and sign in with the Google account that owns your videos."),
        ],
        note: String(localized: "Until the consent screen passes Google's verification, only added test users can connect. Tokens are stored in the Keychain and refresh automatically; reconnect any time from here."),
        portalURL: URL(string: "https://console.cloud.google.com")!,
        portalLinkLabel: String(localized: "Open Google Cloud Console")
    )

    static let facebook = PlatformHelpContent(
        title: String(localized: "Facebook"),
        introduction: String(localized: "Create a Meta app and generate a Page access token for the Facebook Page you want to post to."),
        steps: [
            String(localized: "Go to Meta for Developers, sign in, and create an app (My Apps → Create App)."),
            String(localized: "Add the Facebook Login product to your app."),
            String(localized: "Open Tools → Graph API Explorer, select your app, and generate a token."),
            String(localized: "Sign in with the Facebook account that manages your Page and grant the pages_show_list and pages_manage_posts permissions."),
            String(localized: "Select your Page and copy the Page access token into the Page Access Token field."),
            String(localized: "Use Extend Access Token to convert it into a long-lived token so it does not expire quickly."),
        ],
        note: String(localized: "While your app is in development mode, tokens only work for people with a role in the app (administrator, developer, or tester)."),
        portalURL: URL(string: "https://developers.facebook.com/apps")!,
        portalLinkLabel: String(localized: "Open Meta for Developers")
    )

    static let instagram = PlatformHelpContent(
        title: String(localized: "Instagram"),
        introduction: String(localized: "Instagram's Basic Display API was discontinued in December 2024. Posting uses the Instagram API with Instagram Login, and Instagram fetches your media from a public URL you host yourself."),
        steps: [
            String(localized: "Go to Meta for Developers and create an app."),
            String(localized: "Add the Instagram product and choose Instagram API with Instagram Login."),
            String(localized: "In the product's settings, open Generate access tokens and add your Instagram professional account."),
            String(localized: "Grant instagram_business_basic and instagram_business_content_publish, then generate the user access token. It lasts about 60 days — re-paste it in Settings before it expires."),
            String(localized: "Copy your Meta app's ID from Settings → Basic into the App ID field."),
            String(localized: "Paste the generated token into the User Access Token field."),
            String(localized: "Set up an S3-compatible public bucket (Cloudflare R2, Backblaze B2, or MinIO) and fill in the six media hosting fields in Settings; the public URL base must contain {key}."),
        ],
        note: String(localized: "Your Instagram account must be a professional (business or creator) account. Until your app passes review, it can only publish for accounts with a role in the app. One media item per post — carousels are not supported yet."),
        portalURL: URL(string: "https://developers.facebook.com/documentation/instagram-platform/instagram-api-with-instagram-login/")!,
        portalLinkLabel: String(localized: "Open Instagram API documentation")
    )

    static let telegram = PlatformHelpContent(
        title: String(localized: "Telegram"),
        introduction: String(localized: "Create a bot with BotFather, then find the ID of the chat you want to post to."),
        steps: [
            String(localized: "In Telegram, search for @BotFather (the verified account with a blue checkmark) and start a chat."),
            String(localized: "Send /newbot and follow the prompts: choose a display name and a username that ends in bot."),
            String(localized: "BotFather replies with your HTTP API token — copy it into the Bot Token field."),
            String(localized: "Send any message to your new bot, or add it to a group or channel and post something there."),
            String(localized: "Open https://api.telegram.org/bot<YOUR_TOKEN>/getUpdates in a browser and find the chat ID in the result, then paste it into the Chat ID field."),
            String(localized: "For channels, add the bot as an administrator first; channel IDs typically start with -100."),
        ],
        note: String(localized: "Alternatively, message @userinfobot to get your personal chat ID."),
        portalURL: URL(string: "https://t.me/BotFather")!,
        portalLinkLabel: String(localized: "Open BotFather")
    )

    static let x = PlatformHelpContent(
        title: String(localized: "X (Twitter)"),
        introduction: String(localized: "Sign up for X API access and generate the OAuth 1.0a keys and tokens used to post on your behalf."),
        steps: [
            String(localized: "Go to the X Developer Portal and sign in with your X account. Sign up for a developer account and accept the agreement."),
            String(localized: "Create a project, then create an app inside it (in the new Developer Console, click New App)."),
            String(localized: "Under the app's User authentication settings, set App permissions to Read and Write."),
            String(localized: "Open the Keys and tokens tab and copy your API Key and API Key Secret (consumer keys)."),
            String(localized: "Generate your Access Token and Access Token Secret, then paste all four values into the fields above."),
        ],
        note: String(localized: "X now offers consumption-based pricing with a limited free tier — check docs.x.com for current posting limits."),
        portalURL: URL(string: "https://developer.x.com")!,
        portalLinkLabel: String(localized: "Open X Developer Portal")
    )

    static let tikTok = PlatformHelpContent(
        title: String(localized: "TikTok"),
        introduction: String(localized: "Create a TikTok developer app with the Content Posting API enabled for direct posting."),
        steps: [
            String(localized: "Go to TikTok for Developers, sign up, and create an app (Manage Apps → Create an App)."),
            String(localized: "Add the Content Posting API product to your app and enable the Direct Post configuration."),
            String(localized: "On your app's dashboard, find the Credentials section and copy the Client Key and Client Secret into the fields above."),
            String(localized: "Authorize your TikTok account through TikTok's login flow to obtain an access token, and paste it into the Access Token field."),
            String(localized: "Submit your app for audit. Until it is approved, posted content is restricted to private visibility (sandbox mode)."),
        ],
        note: String(localized: "TikTok access tokens expire after about 24 hours — production apps should refresh them automatically."),
        portalURL: URL(string: "https://developers.tiktok.com")!,
        portalLinkLabel: String(localized: "Open TikTok for Developers")
    )
}
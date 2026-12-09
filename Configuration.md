# Configuration Guide

This guide outlines the steps to obtain the necessary API keys and credentials for each social media platform supported by the SocialMediaManager app.

> **Last verified: December 2026.** Platform onboarding flows change often — if a step no longer matches the provider's console, follow the official documentation linked in each section.

## 1. YouTube (Google Cloud Console — OAuth 2.0)

Publishing videos to YouTube requires an **OAuth 2.0 client**. The app runs the consent flow in the
system browser and stores the tokens in the Keychain; there is no API-key path for uploads.

1.  **Go to Google Cloud Console**: [console.cloud.google.com](https://console.cloud.google.com)
2.  **Create or select a project**:
    *   Click the project dropdown at the top.
    *   Select **New Project** (or an existing one), e.g. "SocialMediaManager".
3.  **Enable YouTube Data API v3**:
    *   Go to **APIs & Services > Library**.
    *   Search for "YouTube Data API v3" and click **Enable**.
4.  **Configure the OAuth consent screen**:
    *   Choose **External** and fill in the required app name and contact email.
    *   Add the Google account(s) you will publish with as **test users**.
5.  **Create an OAuth client ID**:
    *   Go to **APIs & Services > Credentials** → **Create Credentials > OAuth client ID**.
    *   Application type: **iOS**; Bundle ID: `com.azona.productivity.SocialMediaManager`.
    *   Copy the generated **client ID** (it ends in `.apps.googleusercontent.com`).
6.  **In the app**: paste the client ID into YouTube → **Google OAuth Client ID**, then tap
    **Connect Google Account** and sign in.

> **Note:** Until the consent screen passes Google's verification, only accounts added as test
> users can connect, and uploads stay in testing mode. Access tokens refresh automatically;
> revoke access anytime at [myaccount.google.com/permissions](https://myaccount.google.com/permissions).

## 2. Facebook (Meta for Developers — Pages API)

Publishing to a Facebook Page uses the Graph API with a Page access token.

1.  **Register**: Go to [developers.facebook.com](https://developers.facebook.com) and log in.
2.  **Create an App**:
    *   Click **My Apps > Create App**.
    *   Choose the appropriate app type and click **Next**.
    *   Enter a Display Name and Contact Email. Click **Create App**.
3.  **Add Facebook Login**:
    *   Go to **Products** (or Add Product), find **Facebook Login**, and click **Set Up**.
4.  **Generate a Page Access Token**:
    *   Open **Tools > Graph API Explorer** ([developers.facebook.com/tools/explorer](https://developers.facebook.com/tools/explorer)).
    *   Select your app, then generate a token and sign in with the Facebook account that manages your Page.
    *   Grant the **pages_show_list** and **pages_manage_posts** permissions.
    *   Select your Page and copy the resulting **Page access token**.
5.  **Make the Token Long-Lived**:
    *   Use **Extend Access Token** (in Graph API Explorer or the access token debugger) to convert the short-lived user token into a long-lived Page token so it does not expire quickly.

See [Get started with the Pages API](https://developers.facebook.com/documentation/pages-api/getting-started/) for details.

> **Note:** While your app is in **development mode**, tokens only work for people with a role in the app (administrator, developer, or tester). For general availability, submit your app for review.

> **Note (visibility):** Page posts are public content. The Graph API documents a `privacy`
> parameter for user- and group-feed writes, but no audience/privacy parameter for **Page** post
> writes, so the app deliberately offers no per-post visibility choice for Facebook (checked
> 2026-12-06 against the Page Feed / Pages API references).

## 3. Instagram (Meta for Developers — Instagram API with Instagram Login)

> **Important:** Instagram's **Basic Display API was discontinued on December 4, 2024** ([announcement](https://developers.facebook.com/blog/post/2024/09/04/update-on-instagram-basic-display-api/)). The current way to publish is the **Instagram API with Instagram Login**.

1.  **Register**: Go to [developers.facebook.com](https://developers.facebook.com) and log in.
2.  **Create an App**:
    *   Click **My Apps > Create App** and follow the setup flow.
3.  **Add the Instagram Product**:
    *   Go to **Products** (or Add Product), find **Instagram**, and select **Instagram API with Instagram Login**.
4.  **Generate an Access Token**:
    *   In the Instagram product's settings, open **Generate access tokens**.
    *   Add your Instagram **professional account** (business or creator) and grant the permissions needed to read your profile and publish content — for publishing, these are **instagram_business_basic** and **instagram_business_content_publish** (the older `business_*` scope values were retired in January 2025).
    *   Copy the generated **user access token**.
5.  **App ID**:
    *   Your Meta app's ID is shown under **Settings > Basic** — this is the "App ID" field in the app.

See the [Instagram API with Instagram Login documentation](https://developers.facebook.com/documentation/instagram-platform/instagram-api-with-instagram-login/) for details.

> **Note:** Until your app passes review, it can only publish for Instagram accounts with a role in the app. The app's Instagram publisher uses the Instagram Login flow (container create → publish → poll) and pins Graph API version **v27.0** (verified 2026-12-06 against Meta's Graph API changelog).

## 4. Telegram (BotFather)

Telegram uses a Bot API which requires a bot token and a target chat ID.

1.  **Create a bot**:
    *   Open the **Telegram** app on your device.
    *   Search for **@BotFather** (ensure it has the blue verified checkmark).
    *   Start a chat and send the command `/newbot`.
    *   Follow the prompts: enter a display name, then a username (must end in `bot`, e.g., `MySocialManager_bot`).
    *   BotFather will reply with your **HTTP API Token**. Copy and save this secure token.
2.  **Find your Chat ID**:
    *   Send any message to your new bot (or add it to a group/channel and post something there). For channels, add the bot as an **administrator** first.
    *   Open `https://api.telegram.org/bot<YOUR_TOKEN>/getUpdates` in a browser.
    *   In the JSON result, find `"chat": { "id": ... }` — that number is your **Chat ID**. (Channel IDs typically start with `-100`.)
    *   Alternatively, message [@userinfobot](https://t.me/userinfobot) to get your personal chat ID.

## 5. X (Twitter)

X's developer platform moved to a new Developer Console ([console.x.com](https://console.x.com)) with consumption-based pricing and a limited free tier ([docs.x.com](https://docs.x.com/x-api/getting-started/getting-access)).

1.  **Developer Portal**: Go to [developer.x.com](https://developer.x.com) and sign in with your X account. Sign up for a developer account and accept the agreement.
2.  **Create a Project & App**:
    *   Create a new **Project**, then create an **App** within it (in the new console, click **New App**).
3.  **App Permissions**:
    *   Go to the app's **User authentication settings**.
    *   Set App permissions to **Read and Write** (needed to post tweets).
    *   Select **Native App** for the type of app if prompted; enter a placeholder callback URL (e.g., `https://127.0.0.1`) if required.
4.  **Keys & Tokens**:
    *   Go to the **Keys and tokens** tab.
    *   Copy the **API Key and Secret** (OAuth 1.0a consumer keys).
    *   Generate the **Access Token and Secret** (for posting on your own behalf).

> **Note:** X now offers consumption-based billing with no fixed monthly cost; the free tier has limited posting capacity — check [docs.x.com](https://docs.x.com) for current limits. OAuth 1.0a remains supported for posting as your account.

## 6. TikTok (TikTok for Developers — Content Posting API)

1.  **Register**: Go to [developers.tiktok.com](https://developers.tiktok.com) and sign up.
2.  **Create an App**:
    *   Click **Manage Apps > Create an App**.
    *   Fill in the required details (Name, Icon, Category).
3.  **Add the Content Posting API**:
    *   Add the **Content Posting API** product and enable the **Direct Post** configuration.
    *   You will need to provide a Privacy Policy URL and Terms of Service URL.
4.  **Get Credentials**:
    *   On your app's dashboard, the **Credentials** section shows your **Client Key** and **Client Secret**.
5.  **Authorize & Publish**:
    *   Authorize your TikTok account through TikTok's login flow to obtain an **access token**.
    *   TikTok access tokens expire after about **24 hours** (refresh tokens last ~365 days), so production setups should refresh them automatically.
6.  **Submit for Audit**:
    *   New apps start in **sandbox mode**: content posted by unaudited apps is restricted to **private visibility**.
    *   Submit your app for review to lift this restriction.

See [Content Posting API — Get Started](https://developers.tiktok.com/docs/en/content-posting-api-get-started) for details.

---

**Security Note:** Never commit these keys directly to your source control (git). Use the `KeychainHelper` in the app to store them securely or use a `Secrets.xcconfig` file added to your `.gitignore`.

---

## Platform Credentials Reference

The table below summarizes the credentials required for each platform, where to obtain them, and how they are stored in the app. All values for one platform are stored together as a single `PlatformCredential` JSON under the platform's keychain key.

### YouTube

| Field | Keychain Key | Source | Purpose |
|-------|-------------|--------|---------|
| `extra.oauthClientId` | `apiKey_YouTube` | Google Cloud Console → Credentials → OAuth client ID (iOS type) | Identifies the app in Google's OAuth flow |
| `accessToken` | `apiKey_YouTube` | App's Connect flow (system browser) | Bearer token for upload/status APIs (~1 h; refreshed automatically) |
| `refreshToken` | `apiKey_YouTube` | App's Connect flow | Silently obtains new access tokens (valid until revoked) |

- **Key type:** Generic Password
- **Storage:** `apiKey_YouTube` in the iOS Keychain
- **Note:** YouTube appears in the post composer only when the client ID is set AND the account
  is connected (see section 1). The old API-key field was removed — API keys cannot authorize
  uploads.

### Facebook

| Field | Keychain Key | Source | Purpose |
|-------|-------------|--------|---------|
| `accessToken` | `apiKey_Facebook` | Meta for Developers → Graph API Explorer → Page access token | OAuth Page access token for publishing via the Graph API |

- **Key type:** Generic Password
- **Storage:** `apiKey_Facebook` in the iOS Keychain
- **Note:** Requires the `pages_manage_posts` permission; extend the token to a long-lived Page token

### Instagram

| Field | Keychain Key | Source | Purpose |
|-------|-------------|--------|---------|
| `apiKey` | `apiKey_Instagram` | Meta for Developers → Settings > Basic → App ID | Identifies your app |
| `accessToken` | `apiKey_Instagram` | Instagram API with Instagram Login → Generate access tokens | User access token for publishing (~60-day lifetime; re-paste before expiry) |
| `extra.clientToken` | `apiKey_Instagram` | Meta for Developers | Collected in Settings; not currently used by the publisher |
| `extra.s3ApiEndpoint` | `apiKey_Instagram` | Your S3-compatible provider (R2 / Backblaze B2 / MinIO) | API endpoint for object uploads |
| `extra.s3Region` | `apiKey_Instagram` | Your provider | SigV4 signing region (R2 uses `auto`) |
| `extra.s3Bucket` | `apiKey_Instagram` | Your provider | Public bucket name |
| `extra.s3AccessKeyId` | `apiKey_Instagram` | Your provider | SigV4 access key |
| `extra.s3SecretAccessKey` | `apiKey_Instagram` | Your provider | SigV4 secret key |
| `extra.s3PublicUrlBase` | `apiKey_Instagram` | Your provider | Public URL template containing `{key}` |

- **Key type:** Generic Password
- **Storage:** `apiKey_Instagram` in the iOS Keychain
- **Note:** Basic Display API is discontinued — the publisher uses Instagram API with Instagram
  Login (section 3) and hosts media in your S3-compatible bucket, because Instagram fetches media
  from public URLs. One media item per post; carousels are not supported. All six hosting fields
  are all-or-nothing: Settings refuses a partial configuration.

### X (Twitter)

| Field | Keychain Key | Source | Purpose |
|-------|-------------|--------|---------|
| `apiKey` | `apiKey_X` | Developer Portal → Keys & Tokens → API Key | OAuth 1.0a consumer key |
| `apiSecret` | `apiKey_X` (extra: `apiSecret`) | Developer Portal → Keys & Tokens → API Key Secret | OAuth 1.0a consumer secret |
| `accessToken` | `apiKey_X` (accessToken field) | Developer Portal → Keys & Tokens → Access Token | OAuth 1.0a user access token |
| `accessSecret` | `apiKey_X` (extra: `accessSecret`) | Developer Portal → Keys & Tokens → Access Token Secret | OAuth 1.0a user access token secret |

- **Key type:** Generic Password
- **Storage:** `apiKey_X` in the iOS Keychain (all four values stored in the same `PlatformCredential` JSON)
- **Note:** Requires Read and Write app permissions; check current free-tier limits at docs.x.com

### TikTok

| Field | Keychain Key | Source | Purpose |
|-------|-------------|--------|---------|
| `apiKey` | `apiKey_TikTok` | TikTok Developer Console → Credentials → Client Key | Identifies your app in the TikTok API |
| `clientSecret` | `apiKey_TikTok` (extra: `clientSecret`) | TikTok Developer Console → Credentials → Client Secret | Used to generate JWT for API authentication |
| `accessToken` | `apiKey_TikTok` (accessToken field) | Log in with TikTok → OAuth flow | User access token for publishing (expires ~24 h) |

- **Key type:** Generic Password
- **Storage:** `apiKey_TikTok` in the iOS Keychain (all values stored in the same `PlatformCredential` JSON)
- **Note:** Requires the Content Posting API with Direct Post enabled; unaudited apps post in private sandbox mode

### Telegram

| Field | Keychain Key | Source | Purpose |
|-------|-------------|--------|---------|
| `apiKey` | `apiKey_Telegram` | @BotFather → HTTP API Token | Bot token for authenticating Bot API requests |
| `chatId` | `apiKey_Telegram` (extra: `chatId`) | Bot → `getUpdates` → `chat.id` | Target chat/channel/group ID for message delivery |

- **Key type:** Generic Password
- **Storage:** `apiKey_Telegram` in the iOS Keychain (both values stored in the same `PlatformCredential` JSON)
- **Note:** No OAuth required — the bot token provides full API access

---

## Media & Format Limits

> **Last verified: 2026-12-06** (researched against current platform documentation and guides). These limits change often — re-verify before relying on them.

What each platform accepts for video content, via the API paths this app uses:

| Platform | Video length limits | Short-vertical format | Notes |
|----------|--------------------|----------------------|-------|
| **YouTube** | Long-form: 15 min by default, up to 12 h for verified accounts | **Shorts**: vertical or square video ≤ 3 min is classified as a Short *automatically* | There is no API flag to "publish as a Short" — classification follows duration + aspect ratio. Uploads require OAuth 2.0 (see section 1) |
| **Instagram** | Uploaded Reels up to ~15 min (some 2026 guides report up to 20 min); no true long-form | **Reels**: ≤ 3 min recorded in-app; uploaded videos are posted as Reels | Media-only platform. The legacy Graph API exposed a `media_type` parameter (IMAGE / VIDEO / REELS / STORIES) to choose the post format — re-verify against current docs before implementing per-format publishing |
| **TikTok** | ≤ 10 min via the Content Posting API | — | Uploads up to 4 GB; 360–4096 px per side; 23–60 fps |
| **X** | 140 s on the free tier; up to 4 h on Premium (web/iOS) | — | This app currently publishes X posts as text-only |
| **Facebook** | Long-form video supported | — | App posts via Graph API photo/video endpoints |
| **Telegram** | No practical length limit | — | Bot API caps uploads at 50 MB per file |

Notes:

- **The short-vertical trio**: YouTube Shorts (vertical/square, ≤ 3 min), Instagram Reels (9:16), TikTok (9:16). The common denominator is a vertical 9:16 video of roughly ≤ 3 min.
- **Long-form destinations**: YouTube and Facebook are the only discovery surfaces among the six that accept truly long-form video; Telegram accepts anything but offers no discovery.
- **YouTube Shorts classification is not selectable**: a per-platform "publish as Short" setting for YouTube can only *predict* the classification (duration + aspect ratio), never choose it.
- Sources: [Google Help — three-minute Shorts](https://support.google.com/youtube/answer/15424877), [EchoWave — Instagram video length](https://echowave.io/blog/instagram-video-length/), [SocialCal — Instagram length limits](https://www.socialcal.app/blog/instagram-video-length-limits-2026), [Postminion — TikTok limits](https://postminion.com/blog/tiktok-video-length-and-size-limits), [BuzzVoice — X video limits](https://buzzvoice.com/blog/how-long-can-twitter-videos-be).

---

## Platform Content Support

The table below summarizes which content fields each platform supports. The app model includes `title`, `content`, and optional media (images/videos).

| Platform | Title | Content | Image | Video | Notes |
|----------|-------|---------|-------|-------|-------|
| **YouTube** | `snippet.title` | `snippet.description` | No | Yes | Image-only posts return `.failed`; videos are uploaded as MP4 with async processing |
| **Facebook** | No | `feed.message` / `caption` / `description` | Yes | Yes | Text, photo, and video all supported via Graph API |
| **Instagram** | No | Media `caption` | Yes | Yes | Media-only platform; text-only posts return `.failed` |
| **X (Twitter)** | No | Tweet `text` | No | No | Text-only; character limit enforced by `SocialPlatform.characterLimit` (4000) |
| **TikTok** | `post_info.title` | `post_info.description` | Yes | Yes | Media-only platform; text-only posts return `.failed`; async polling for processing |
| **Telegram** | No | `sendMessage` text / photo caption | Yes | No | Text and photo support; no video upload in current implementation |
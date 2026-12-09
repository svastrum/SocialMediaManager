# App Store Submission Prep — SocialMediaManager

Worksheet for the App Store review-prep increment (docs/config half).
Everything the developer must decide or do by hand is collected in the final
section, **Manual steps for the user**.

Facts used throughout: SwiftUI iOS app, bundle ID `com.azona.productivity.SocialMediaManager`;
publishes to Facebook, Instagram, X, YouTube, TikTok, Telegram using the **user's own
credentials**; no third-party SDKs, no analytics, no tracking, no developer-operated servers;
credentials in the iOS Keychain; post media in the app's Application Support container;
uploads go device → platform API directly; Google/YouTube sign-in via system browser (OAuth PKCE).

---

## a) Privacy nutrition labels — recommended answer: "Data Not Collected"

**Recommendation: select "Data Not Collected"** in App Store Connect → App Privacy.

Reasoning:

- Apple's definition of "collection" is the developer (or a third party acting for the
  developer) *reading or receiving* data about the user or the device. SocialMediaManager has
  no servers, no analytics, no crash reporting, no SDKs — the developer never receives any
  data. Nothing is collected in Apple's sense.
- The credentials, posts, and media never leave the device except when the user explicitly
  publishes, and then they go **directly to the platform the user chose, authenticated with
  the user's own credentials**. The developer is not a recipient, is not "acting on behalf of
  a third party" in Apple's sense, and does not link the data to identity.
- Apple's own guidance for apps that only let users connect their own accounts to third-party
  services (the standard "client-only" pattern) is that the developer collects nothing.

**Counter-argument / caveats — read before choosing:**

1. **The uploads are real data flows.** Apple *could* take the position that data leaving the
   device to third parties at the user's direction still needs to be declared, even if the
   developer never sees it — under "Data Linked to You" or with a "Third-Party Advertising /
   Analytics / Functionality" purpose. In practice, App Review has accepted "Data Not
   Collected" for exactly this client-only pattern many times, but there is no published
   guarantee. If challenged, the honest fallback is: declare no *collection* by the developer,
   and be ready to explain the user-directed, user-credential model in Review Notes (draft
   below in section (d)).
2. **Google/YouTube token handling.** The OAuth flow runs through Google's own consent screen
   in the system browser; tokens land in the Keychain on-device. The developer never touches
   them. This strengthens the "not collected" position — but note that Google's own data-use
   disclosures apply to the Google sign-in, not to this app's privacy label.
3. **Consistency requirement.** Whatever is chosen here must match the public Privacy Policy
   (docs/site/privacy.html) and the `NSPrivacyCollectedDataTypes` array in
   `SocialMediaManager/PrivacyInfo.xcprivacy` (currently empty — consistent with "Data Not
   Collected"). If the label choice ever changes, all three must change together.
4. **App Review question 1** ("Are you collecting any data...?") should be answered "No" to be
   consistent. If App Review disagrees they will ask; the Review Notes draft pre-empts this.

## b) Export compliance (ITSAppUsesNonExemptEncryption)

The app uses only HTTPS/TLS to platform APIs (Apple's standard networking stack, `URLSession`).
Under the BTSR exemption for information-and-newsstyle-software using only exempt encryption
(HTTPS/TLS, AES-GCM in the OS), the app qualifies.

**Answer in App Store Connect: "No" / exemption applies** — specifically, when asked whether
the app uses encryption, choose that it uses only encryption exempt under Category 5 Part 2
(and/or the §734.3(b)(3) / TSU public-availability exemptions), or simply answer "No" to
non-exempt encryption. Because the app makes no custom cryptographic choices (all TLS is the
OS's), you can also set `ITSAppUsesNonExemptEncryption = NO` in Info.plist so no per-upload
export-compliance prompt appears. (If a future increment adds custom crypto — e.g. the S3
SigV4 signing path counts as standard HTTPS auth, still exempt — re-check.)

## c) Age rating questionnaire (App Store Connect → Age Rating)

Expected profile:

- **No user-generated content sharing with others by the app itself** — the app *publishes to*
  social platforms, but the questionnaire asks about content *within* the app. There is no
  chat, no profile, no friend system. However, be aware: some reviewers treat "enables users
  to share content publicly" (publishing to social platforms) as unlimited-access web service /
  user-generated content distribution. If the questionnaire asks whether the app lets users
  access or share user-generated content from others or share content publicly, the honest
  answers are: shares content publicly **yes** (to platforms the user controls), content from
  others **no**.
- Unfiltered web access: **no** (the app talks only to the platform APIs it is configured for;
  the Google sign-in opens Google's own consent page in the system browser).
- Gambling, horror, mature/suggestive themes, medical treatment: **none**.
- Advertising: **none**.
- Expected outcome: **4+** if the UGC questions are answered "no content from others"; possibly
  **12+** if "shares user-generated content publicly" is answered "yes" — both are acceptable;
  do not under-answer. The app can be used to publish arbitrary user text, so if in doubt pick
  the higher rating; Apple's calculator is authoritative.

## d) Draft App Review notes (paste into App Store Connect → Review Notes; edit as needed)

> SocialMediaManager is a bring-your-own-credentials publishing client. It has no
> developer-operated servers and no accounts, so **a demo account is not possible and not
> needed**: the distinction is that every credential belongs either to the app's developer
> (there are none) or to the individual user/reviewer. The app stores all data locally
> (SwiftData + Application Support files) and credentials in the iOS Keychain. It contains no
> analytics, tracking, or third-party SDKs.
>
> To exercise the app, reviewers can:
>
> 1. Create posts (title, text, attach photos from the photo picker) — no credentials needed.
> 2. Open Settings to see the per-platform credential screens. To fully test publishing, a
>    reviewer would need their own platform credentials, which they may supply:
>    - **Telegram:** create a bot with @BotFather, paste the bot token + chat ID.
>    - **YouTube:** the app opens Google's OAuth consent screen in the system browser
>      (ASWebAuthenticationSession, PKCE). The reviewer signs in with their own Google account.
>      NOTE: the developer's Google Cloud project is in "testing" mode (pending Google
>      verification), so **only Google accounts added as test users on the project can complete
>      the consent screen**. Test-user emails will be provided on request before review; please
>      contact us and we will add the review account.
>    - **Facebook/Instagram, X, TikTok:** require the reviewer's own developer-app credentials
>      (Meta Graph page token, X OAuth token, TikTok access token). These cannot be pre-shared;
>      the Settings screens validate and store whatever token the reviewer supplies.
> 3. Publishing without credentials fails with a clear in-app error — this is expected
>    behavior, not a bug.
>
> Privacy: the app collects no data (see attached privacy policy URL and the app's privacy
> manifest, which declares only the file-timestamp reason API for reading file sizes inside
> the app's own container).

**Action item:** before submission, add the App Review Google account's email to the Google
Cloud project's test users (or complete Google verification), and record that email here.

## e) Demo video storyboard (App Store preview, 15–30 s)

Suggested beats (~4 s each):

1. **Home screen / post grid** — hexagonal tiles, a few existing posts. Establishes the app.
2. **Compose** — new-post form: type a title and description.
3. **Attach media** — photo picker selecting 2–3 photos; thumbnails appear.
4. **Platform toggles** — the six platform switches; toggle Instagram + YouTube on.
5. **Settings → Connect flows** — brief cut of the Settings credential screens; the Google
   system-browser consent sheet for YouTube (real-device capture).
6. **Publish** — tap Publish; per-platform progress/result indicators turn green.
7. **Result** — the published post appears with its publication status; optionally cut to the
   actual post live on one platform (phone screen recording).
8. **End card** — app icon + name + "Your credentials. Your posts. Your device."

Note: the **real-device Google consent run** (ROADMAP manual-verification item 1) doubles as
beat 5 footage — capture the screen during that test. Record on a physical device (Simulator
capture is acceptable but device footage looks sharper); 6.9" iPhone class for the phone
preview frame.

## f) Screenshot checklist

Required size classes for a phone+iPad universal listing (iPhone screenshots are mandatory;
iPad screenshots are mandatory only if the app supports iPad — this app does):

- [ ] **iPhone 6.9"** (1290×2796 — iPhone 16 Pro Max class): 3–10 screenshots. Required for
      submission.
- [ ] **iPhone 6.5"** (1242×2688 — iPhone 11 Pro Max / XS Max class): required only if the
      6.5" display is still a supported configuration for the listing; Xcode's 6.7"/6.9" set
      usually suffices — check what App Store Connect asks for at upload time (it auto-detects
      missing required sizes).
- [ ] **iPad 13"** (2064×2752 — M4 iPad Pro class): 3–10 screenshots. Required because the app
      runs on iPad.
- [ ] **Mac screenshots**: not needed now — they come with the universal/Mac increment
      (ROADMAP items 7–8); macOS listings require 1280×800+ screenshots at that time.
- Content guidance: compose screen with media attached; platform toggles; Settings connect
  screen (blur/obscure any real tokens!); publish result grid. No real personal data or real
  credentials visible in any screenshot.

## g) Required URLs (App Store Connect)

- **Privacy Policy URL:** `https://svastrum.github.io/SocialMediaManager/privacy.html`
- **Support URL:** `https://svastrum.github.io/SocialMediaManager/support.html`
- (Optional but recommended) Marketing URL: `https://svastrum.github.io/SocialMediaManager/`

Project-page URL shape confirmed: GitHub Pages project sites serve at
`https://<owner>.github.io/<repo>/`, so with owner `svastrum` and repo `SocialMediaManager`
the URLs above are correct **provided the repo (or an alternative host) is made public** — see
the blocker in section (h).

The app must also declare these URLs in App Store Connect → App Information / App Store
tab; the privacy policy URL is checked by App Review and must be reachable at review time.

## h) Manual steps for the user

1. **[RESOLVED 2026-12-07] GitHub Pages is enabled and the site is live.** The repo was made
   public; Pages was enabled with Source = GitHub Actions (`build_type=workflow`), and after a
   provisioning delay the first deploy succeeded. Verified live:
   https://svastrum.github.io/SocialMediaManager/ (index, privacy.html, support.html all 200).
   The `.github/workflows/pages.yml` workflow redeploys on every push to `main` touching
   `docs/site/**` (or via Actions → Deploy site to Pages → Run workflow). If a future deploy
   fails with "Deployment failed, try again later", retry the workflow once — it is a known
   transient Pages-service error right after enablement/visibility changes.
2. **Fill the contact email** in `docs/site/privacy.html` (marked `FILL IN` — currently a
   placeholder). App Store Connect requires a working privacy contact email; the policy page
   must show a real address before submission. Also fill the effective date. **Confirm the
   support channel**: `docs/site/support.html` currently points users at the GitHub repository's
   issue tracker — while the repo is private that link is unusable for the public; before
   submission decide whether to make the repo public, switch the support page to an email
   address, or point it at another channel, and edit `support.html` to match.
3. **App Store Connect answers** to enter (from sections a–c above):
   - App Privacy: **Data Not Collected** (with the caveats in section (a) understood).
   - Export compliance: exempt / `ITSAppUsesNonExemptEncryption = NO` (section b).
   - Age rating: complete the questionnaire per section (c); expect 4+ or 12+ depending on the
     UGC question answers — do not under-answer.
   - Privacy Policy URL + Support URL: section (g).
   - Review Notes: paste the draft from section (d), after adding the review Google account as
     a test user (or completing Google verification) and recording that account here: ______.
4. **Screenshots** per section (f) checklist; **demo video** per section (e) storyboard
   (capture during the real-device Google consent run).
5. Decide the repo-visibility question (step 1) **before** setting the App Store Connect URLs —
   Review will click them.

---

## Privacy manifest audit result (for the record)

`SocialMediaManager/PrivacyInfo.xcprivacy` declares exactly one required-reason API category:

- **File timestamp APIs** (`NSPrivacyAccessedAPICategoryFileTimestamp`) with reason
  **C617.1** — Apple's prescribed reason: *"Declare this reason to access the timestamps,
  size, or other metadata of files inside the app container, app group container, or the app's
  CloudKit container."*

Evidence in code: `FileManager.default.attributesOfItem(atPath:)[.size]` at
`SocialMediaManager/Logic/MediaStore.swift:67` (used by every publisher and by the post-entry
size total) and `SocialMediaManager/Logic/Publishers/YouTubePublisher.swift:230`
(Content-Length header for resumable upload). The files are inside the app's Application
Support container (the app container), and the accessed attribute is file **size/metadata**,
which C617.1's text explicitly covers.

Audit of the other four categories (all negative):

- **User defaults** (`CA92.1` etc.): no `UserDefaults` usage anywhere in the app target.
- **Disk space** (`85F4.1`, `E174.1`, ...): no `volumeAvailableCapacity`,
  `attributesOfFileSystem`, `statfs`/`statvfs`, or system-free-size resource keys.
- **System boot time** (`35F9.1`, ...): no `systemUptime` or `mach_absolute_time`.
- **Active keyboards** (`3EC4.1`, `54BD.1`): no `activeInputModes`.

Tracking: `NSPrivacyTracking` = false, `NSPrivacyTrackingDomains` empty,
`NSPrivacyCollectedDataTypes` empty — consistent with the "Data Not Collected" label
recommendation in section (a).

Sources consulted: Apple Developer documentation "Describing use of required reason API"
(developer.apple.com/documentation/bundleresources/describing-use-of-required-reason-api) and
the `NSPrivacyAccessedAPIType` reference page (reason-code texts, including C617.1);
Apple privacy-manifest-files documentation. Reason-code catalog cross-checked against current
third-party summaries (kalloslabs.com 2026 review, NativeScript blog) — all agree C617.1 is
the app-container size/metadata reason and CA92.1 is the app-only user-defaults reason.
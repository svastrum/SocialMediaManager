# User actions checklist

> Everything the agent cannot do (browser/Keychain/app-account steps, real-device checks,
> product decisions), consolidated 2026-12-09 after the accessibility pass completed.
>
> **Repository note:** PR numbers referenced below (#15, #20–#23) belong to the pre-reset
> repository history — the repo was recreated with a single fresh commit on 2026-12-09 and
> those PR pages no longer exist. The markers consolidated in this file supersede them.

## A. App Store submission

Worksheet: `docs/appstore/submission-prep.md` (sections a–h referenced below).

1. **Fill the contact email + effective date** in `docs/site/privacy.html` (marked `FILL IN`).
   App Store Connect requires a working privacy contact email; the policy page must show a real
   address before submission.
2. **Confirm the support channel**: the repo is PUBLIC (2026-12-07), so the GitHub issue-tracker
   link in `docs/site/support.html` is usable — decide whether that's the channel you want or
   switch the page to an email/other channel, and edit the page to match. Redeploys happen
   automatically on push to `main` touching `docs/site/**`.
3. **App Store Connect answers** (worksheets in the prep doc):
   - App Privacy: **Data Not Collected** (section a caveats).
   - Export compliance: exempt — `ITSAppUsesNonExemptEncryption = NO` (section b).
   - Age rating: questionnaire per section c — expect 4+ or 12+ depending on the UGC answers;
     do not under-answer.
   - Privacy Policy URL + Support URL: section g (both Pages URLs are live).
   - Review Notes: paste the draft (section d) **after** adding the review Google account as a
     test user (see B) and recording that account in the blank line.
4. **Screenshots** per section f checklist; **demo video** per section e storyboard — capture the
   video during the B consent run.

## B. Real-device verification — YouTube OAuth (highest priority)

Needs a physical device + a real Google account. Prerequisite: a YouTube OAuth client ID
entered in Settings → YouTube (see `Configuration.md`; iOS-type client).

1. **Consent run**: ASWebAuthenticationSession → Google consent → callback → token exchange.
   Headless coverage is fake-runner only; this is the single most important unverified path.
   Record the screen here for the demo video.
2. **Reverse-client-ID redirect**: the iOS-type OAuth client accepts the runtime-derived
   `com.googleusercontent.apps.<id>` redirect.
3. **Refresh token**: `access_type=offline` + `prompt=consent` reliably returns one.
4. **`.mov` uploads**: `Content-Type: video/mp4` accepted for `.mov` sources (expected yes —
   YouTube transcodes).
5. **Test users**: until the consent screen passes Google verification, only test users can
   connect — add the review account (and your own) in Google Cloud Console → APIs & Services →
   OAuth consent screen → Test users.
6. Unverified-app behavior observed: only test users connect (expected until verification).

## C. Device / UI manual markers

### Editor (increment 6b, PR #15)
1. **Writing Tools**: the system menu appears in the content field (UITextView feature).
2. **iPad hardware keyboard**: formatting toolbar UX is usable with a physical keyboard.
3. **macOS fallback smoke**: the app builds and the macOS editor/toolbar work (no Writing
   Tools claimed there).

### Accessibility Phases 1–4 (PRs #20–#23)
1. **VoiceOver pass, compose → Settings → detail**: content editor named ("Post content"),
   media picker named, hexagon tiles announce as buttons, Retry button named in a
   failed-publish state.
2. **Settings fields**: every credential field announces its name (the onboarding gate);
   help buttons announce "Setup instructions".
3. **Character counter**: VoiceOver reads "N of M characters"; past the limit a triangle
   marker appears and the label adds "over limit" (paste 4001+ characters to see it).
4. **Large text** (Settings → Accessibility → Display → larger sizes, ≥ AX): the post list
   switches from hexagons to standard rows (title + date + draft badge); rows select into
   the detail pane.
5. **Touch targets** (44pt): disclosure chevron, media remove chip, Select All — the Settings
   help button and toolbar buttons are test-covered; these three need configured platforms /
   seeded media to appear.
6. **Visuals**: emberDark tiles in light AND dark; solid Draft badge over photos;
   publication-status card reads as a subtle elevated surface in dark mode (not a gray haze).
7. **Media strip** (seed a photo/video via compose): chips announce "Photo N of M" /
   "Video N of M"; each remove button is a separate VoiceOver element; the add/replace pill
   sits below the strip.
8. **Help sheets**: steps read as one element each ("Step N: …"); the accent "N." prefix looks
   clean across all six platforms' sheets.
9. **Reduce Motion ON**: the posting overlay appears without animation.
10. **Reduce Transparency ON**: photo-tile background and the compose loading scrim render
    solid.
11. **Hardware keyboard**: Return posts (compose), Esc cancels (compose + Settings),
    ⌘S saves draft / saves credentials.

## D. Increment 5 — macOS DMG (parked on `feature/macos-dmg`)

Prerequisites — both are browser+Keychain steps that cannot be delegated:

1. **Developer ID Application certificate** (requires a paid Apple Developer membership):
   create it at developer.apple.com → Certificates, Identifiers & Profiles, download, install
   (it must land in the login keychain). Verify with:
   `security find-identity -v -p codesigning | grep "Developer ID Application"`
   — today the machine has only "Apple Development: Dmitriy Filyushin (454FB6NCDX)".
2. **Notary profile**: generate an app-specific password at appleid.apple.com, then
   `xcrun notarytool store-credentials` to create the profile the build script expects
   (T5 Step 1 checkpoint in the branch's ledger).

Then the increment resumes on `feature/macos-dmg`: the build-script checkpoint is committed,
Tasks 2–5 (sign/DMG run, failure path, notarization e2e, worksheet) are pending, and no PR
was opened — the e2e gate was unverified when the increment paused, so merging early would
have lied. Say "resume increment 5" once the cert exists.

## E. Optional deferred candidate (needs your approval to scope)

- **YouTube Shorts guidance** — ROADMAP candidate: classify/label vertical ≤3:00 uploads as
  Shorts in the compose flow (the hard 12h/256GB limits already ship; the 15-min unverified
  cap is deliberately not encoded).
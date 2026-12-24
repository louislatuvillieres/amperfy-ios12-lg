# Amperfy iOS 12 fork

Personal fork of [Amperfy](https://github.com/BLeeEZ/amperfy) based on tag **v1.1.1** (July 2022), the last
version known to run on my device. Goal: restyle it into an Apple Music / Arpeggi-like player
for an **iPhone 6 on iOS 12.5.7 (jailbroken, Chimera + AppSync Unified)** used as a dedicated DAP.
The Subsonic server is Aurral, on my homelab behind Nginx Proxy Manager (HTTPS, Let's Encrypt).

License: GPLv3 (keep LICENSE and attribution to the original project).

## Hard constraints (iOS 12)

- Deployment target is **iOS 12.1**. Never raise it.
- **No SwiftUI, no Combine, no async/await, no `UIScene`/SceneDelegate, no SF Symbols (`UIImage(systemName:)`)**:
  all are iOS 13+. Use UIKit, GCD/closures, image assets.
- Any API newer than iOS 12 must be wrapped in `if #available(iOS 13, *)` with an iOS 12 fallback,
  and the iOS 12 path is the one that matters.
- No dark mode APIs from iOS 13 (`UIColor.systemBackground`, `traitCollection.userInterfaceStyle`):
  define our own colors.
- Keep the existing stack: UIKit + XIB/storyboards, Core Data, Carthage deps
  (LNPopupController, SnapKit, MarqueeLabel, NotificationBanner, ID3TagEditor) and SPM deps
  (VYPlayIndicator, CallbackURLKit). LNPopupController already provides the Apple Music-style
  mini player / popup; build on it.
- AVPlayer on iOS 12 plays FLAC natively (since iOS 11) but not Opus/OGG: rely on server-side transcoding for those.

## Building (no Mac available)

I develop on Linux (CachyOS). The project can't be built locally: XIBs, storyboards, the Core Data
model and asset catalogs need Xcode tools that only exist on macOS.

The build runs on **GitHub Actions** (`.github/workflows/build-ipa.yml`, macOS runner):
- Every push to `main` builds an unsigned, ldid-fakesigned `Amperfy-ios12.ipa` artifact.
- Check a run: `gh run list --limit 5`, `gh run watch`, `gh run view --log-failed`
- Download the IPA: `gh run download --name Amperfy-ios12`
- Full compiler output: `gh run download --name xcodebuild-log`

Because each build takes several minutes, **read the code carefully and check iOS 12 API
availability before pushing** rather than iterating by trial and error. Group related changes
into one push.

## Installing on the iPhone

iPhone connected over USB, libimobiledevice installed:

    ideviceinstaller -i Amperfy-ios12.ipa

(AppSync Unified on the device accepts the fakesigned app.) Alternative: copy the IPA to the
phone and install it with Filza.

## Working style

- Speak to me in French; code, comments and commit messages in English.
- Before a big change (new screen, refactor), propose a short plan and wait for my OK.
- Small, focused commits. Don't push without telling me what the push contains.
- When you change UI, describe what it should look like so I can check on the device.

## Design direction

Apple Music / Arpeggi feel: large artwork, bold large titles, clean white/black backgrounds,
a full-screen player with big cover art, rounded corners, generous spacing.
Accent color: Apple Music pink (#FA2D48, `UIColor.appAccent`). Never orange.

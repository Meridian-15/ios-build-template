# iOS TestFlight GitHub Actions template

A minimal MIT SwiftUI app template with a GitHub Actions workflow that tests on the iOS Simulator, code-signs without `errSecInternalComponent`, and uploads to TestFlight. Runs on GitHub's Apple silicon or Intel Macs, or on your own self-hosted Mac, whichever is free first.

- **Tests on every push.** Runs in the iOS Simulator right away, with no Apple Developer account required.
- **Signs with an isolated keychain,** created for one run and deleted afterwards. Your login keychain is never touched.
- **Fails fast on missing secrets.** Missing secret, wrong password, expired profile, or mismatched bundle ID each print a plain error before waiting for a Mac.
- **Cleans up after itself,** so a self-hosted Mac doesn't fill up with stale keychains, provisioning profiles, and old builds.

No Fastlane, no Ruby, no external packages. Nine short shell scripts you can read, MIT.

## Start

1. Click **Use this template** at the top of this page. The first test run starts on its own.
2. Change the three lines in [App.xcconfig](App.xcconfig): your app's ID, its name, its version.
3. To sign it, you need Apple's [Developer Program](https://developer.apple.com/programs/) (US$99 a year) and three secrets, see below.
4. Go to **Actions, iOS, Run workflow**. A few minutes later, `App.ipa` is there to download. Tick the box, or push a tag like `v1.0`, and it goes to TestFlight.

You already have an app? Copy `ci/` and `.github/workflows/ios.yml`, put your project's and scheme's name into `ci/test.sh` and `ci/archive.sh`, and set `PROVISIONING_PROFILE_SPECIFIER = $(CI_PROFILE)` on your app target, as in `App.xcconfig`.

## The three secrets

Until they're there, the run stops after a few seconds and names the ones that are missing:

```text
Can't sign yet, because these secrets are missing: CERTIFICATE_P12, CERTIFICATE_PASSWORD
```

**1. The certificate.** This works on Windows and Linux too:

```sh
openssl req -new -newkey rsa:2048 -nodes -keyout app.key -out app.csr -subj "/emailAddress=you@example.com/CN=Your Name/C=US"
```

Upload `app.csr` under [Certificates](https://developer.apple.com/account/resources/certificates/add), type **Apple Distribution**, and download `distribution.cer`. Then:

```sh
openssl x509 -inform der -in distribution.cer -out distribution.pem
openssl pkcs12 -export -legacy -inkey app.key -in distribution.pem -out certificate.p12
base64 < certificate.p12 | gh secret set CERTIFICATE_P12
gh secret set CERTIFICATE_PASSWORD   # the password you just chose
```

`-legacy` is for OpenSSL 3 and newer. Leave it out if your OpenSSL doesn't know it. Keep `app.key` somewhere safe and out of the repository: Apple doesn't have a copy. If the certificate is already in Keychain Access on a Mac, export it from there together with its key.

**2. The profile.** Under [Identifiers](https://developer.apple.com/account/resources/identifiers/add/bundleId), add your app's ID. Under [Profiles](https://developer.apple.com/account/resources/profiles/add), choose **App Store Connect**, that ID and that certificate. Then:

```sh
base64 < profile.mobileprovision | gh secret set PROVISIONING_PROFILE
```

It has to be one you made there. Xcode refuses the ones it made for itself.

**For TestFlight,** create the app in [App Store Connect](https://appstoreconnect.apple.com/apps) and a [key](https://appstoreconnect.apple.com/access/integrations/api) with the role App Manager:

```sh
gh secret set APP_STORE_KEY < AuthKey_XXXXXXXXXX.p8
gh secret set APP_STORE_KEY_ID       # the ten characters in the file's name
gh secret set APP_STORE_ISSUER_ID    # shown above the list of keys
```

## Which Mac it runs on

[Pick a free Mac](https://github.com/Meridian-15/pick-a-free-mac) decides, and its log says why.

| | It can use | Why |
| --- | --- | --- |
| Tests | `macos-26` or `macos-26-intel` | GitHub is short of Apple silicon, and its Intel Macs usually start right away |
| Signing | `xcode-27` | It's the only one with Xcode 27, and [from April 2027 Apple only takes apps built with that](https://developer.apple.com/app-store/submitting/) |
| Both | Your own Mac, if it's free | You don't wait, and GitHub [doesn't charge minutes for it](https://docs.github.com/en/billing/concepts/product-billing/github-actions) |

**To use your own Mac,** in a private repository only:

1. Add it under Settings, Actions, Runners, New self-hosted runner. Give it a label of its own, like `my-mac`.
2. Save that label as the repository **variable** `MY_MAC`.
3. Save a token as the secret `READ_RUNNERS`, so the workflow can see whether your Mac is busy. [How to make one](https://github.com/Meridian-15/pick-a-free-mac#your-own-mac-first).

It needs Xcode, opened once, and an iPhone simulator: `xcodebuild -downloadPlatform iOS`. In a public repository the workflow ignores your Mac, because a stranger's pull request could run code on it. [GitHub warns about that](https://docs.github.com/en/actions/reference/security/secure-use).

For a private repository, GitHub's Macs [cost US$0.062 a minute](https://docs.github.com/en/billing/reference/actions-runner-pricing) after what your plan includes, as of December 2026.

## Why builds stop signing after five minutes

A new keychain locks itself again after 300 seconds. Xcode signs at the very end. So a build of four minutes works, and one of six fails:

```text
errSecInternalComponent
```

[ci/sign-in.sh](ci/sign-in.sh) gives the keychain six hours. It also handles four other things that people run into:

- **macOS wants to ask someone** whether `codesign` may use the key. `set-key-partition-list` answers that ahead of time.
- **Many recipes drop your login keychain from macOS's list** for good. This one adds its own in front, and only takes that one off again.
- **A crashed run leaves its keychain and profile behind.** The next run removes both if they're older than six hours.
- **The certificate isn't the one in the profile.** It compares them before the build, not after.

On your own Mac, compiled pieces stay for a week, so the next test run is faster. A build for the store always starts from zero.

## What it doesn't do

- **Widgets, watch apps and other extensions** each need a profile of their own. This template signs one app.
- **Screenshots and the store page.** For those, look at [fastlane](https://fastlane.tools).
- **Expo and Flutter.** They have [their](https://docs.expo.dev/build/introduction/) [own](https://docs.flutter.dev/deployment/cd) ways, and both are easier for that.
- An app with an Xcode project and no special steps may be better off with [Xcode Cloud](https://developer.apple.com/xcode-cloud/). It doesn't need any of these secrets, and 25 hours a month come with Apple's membership.

## What leaves your build

The template scripts send nothing home and collect no telemetry. They only talk to Apple when you run the optional TestFlight upload (`xcrun altool`). The runner-picker step ([Meridian-15/pick-a-free-mac](https://github.com/Meridian-15/pick-a-free-mac)) downloads one shared public status file from roomier.dev without sending your repository name, secrets, or code; if you set `READ_RUNNERS`, that token only goes to GitHub.

## What was tried, and what wasn't

- **On GitHub Actions (December 28, 2026):** the `pick` job chose `macos-26-intel` via `Meridian-15/pick-a-free-mac@v1`, and the `test` job built and ran the unit tests in the iOS Simulator on GitHub's runner ([passing run](https://github.com/Meridian-15/ios-build-template/actions/runs/52325431073)).
- **On a Mac with macOS 27.0.1 and Xcode 27.3 (December 27, 2026):** archiving, signing, and exporting `App.ipa` with a development profile and automatic signing, plus compiling the tests.
- **On an Intel Mac with macOS 14.8.3 (December 27, 2026):** `ci/selftest.sh` (all 20 checks), plus reproducing the 300-second keychain lock (`codesign` failed with [`errSecInternalComponent`](https://roomier.dev/mac/codesign-errsecinternalcomponent?from=github) after 330 seconds on a default keychain and succeeded with `ci/sign-in.sh`).
- **Not yet run end-to-end on GitHub's runners:** the `ship` job with a real App Store distribution profile and the optional TestFlight upload (`xcrun altool`). The workflows were checked with [actionlint](https://github.com/rhysd/actionlint) 1.7.12.

If one of those doesn't work for you, please tell us.

```sh
ci/selftest.sh    # tries the scripts with made-up certificates. No Apple account, no Xcode, a few seconds
```

---

Made by [Roomier](https://roomier.dev/?from=github), Meridian 15 Ltd., Calgary, Canada. Need a dedicated Mac mini for private GitHub Actions builds without waiting in the [GitHub Actions macOS queue](https://roomier.dev/mac/github-actions-macos-queued?from=github)? We rent a whole Mac mini M6 in Calgary (12 cores, 16 GB of memory, 245 GB of disk with 130 GB free, standard user without `sudo`; Xcode 27.3, the iPhone simulator, CocoaPods, fastlane, Flutter, Capacitor, archiving and temporary-keychain signing all work without `sudo`, no Apple account needed to build) for [US$139 a month](https://roomier.dev/mac/order?for=month&from=github) (compared with Bookingmac M4 at $140/month or [Scaleway M4-S at €169/month](https://roomier.dev/mac/scaleway-mac-mini-out-of-stock?from=github) as of January 1, 2027; [live availability across 45 providers](https://roomier.dev/mac/available-now?from=github)), [US$15 a day](https://roomier.dev/mac/order?for=day&from=github) ([what to prepare first](https://roomier.dev/mac/rent-a-mac-for-a-day?from=github)), or US$59 a week, with no upfront ID check; cancel any day and pay only for the days you had it. Day and week rentals end on their own. Monthly rentals renew until you cancel. When a rental ends, Roomier deletes your user account, files, apps and disk keys. macOS retains application names in a system log that cannot be erased. The next renter may see those names. Paid orders receive an automatic full refund if not delivered within 24 hours. Listed on [SuperCI](https://superci.dev/benchmarks/prices), [SaaSHub](https://www.saashub.com/roomier-dev), and [AgentDrawer](https://agentdrawer.com/tools/roomier/). In [one night's timed run across three open iOS apps](https://roomier.dev/mac/mac-mini-m6-vs-github-macos-runner?from=github), the same script took 3 min 9 s on our M6 vs 35 min 9 s on GitHub's standard 3-core macOS runner (18 s median, 17 to 20 s, vs 189 s three-run median on `xcode-27`: 139, 189, and 210 s, with a fourth traced run at 129 s, for a clean NetNewsWire build; GitHub's Macs stay free for public repos). This template works on GitHub's Macs or your own without renting from us. Issues or questions: hello@roomier.dev.

[MIT License](LICENSE). We're not affiliated with Apple or GitHub. Xcode, TestFlight and iPhone are trademarks of Apple Inc. GitHub is a trademark of GitHub, Inc.

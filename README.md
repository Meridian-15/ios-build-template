# iOS build template

A small iPhone app with a workflow that tests it, signs it and sends it to TestFlight. It runs on GitHub's Macs or on your own, whichever is available. Made for people who wait for a Mac, or fight with `errSecInternalComponent`.

- **Tests on every push.** That works right away, without an Apple account.
- **Signs with a keychain of its own,** made for one run and deleted after it. Your login keychain isn't touched.
- **Says what's missing.** No secret yet, wrong password, expired profile, profile for another app: each one gets a clear sentence, most of them before the build starts.
- **Cleans up,** so your own Mac doesn't fill up with keychains, profiles and old builds.

No fastlane, no Ruby, no packages. Nine short shell scripts you can read, MIT.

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

On December 27, 2026:

- **On a Mac with macOS 27.0.1 and Xcode 27.3:** archiving, signing and exporting `App.ipa`, with one of Apple's development profiles and automatic signing. The tests compile.
- **On an Intel Mac with macOS 14.8.3:** `ci/selftest.sh`, all of it. And the five minutes above: with a fresh keychain, `codesign` worked right away and ended with `errSecInternalComponent` after 330 seconds. With this template's keychain, it still worked.
- **Not yet:** a run on GitHub's own Macs, signing the way the workflow does it, with an App Store profile of your own, the upload to TestFlight, and the tests running in a simulator. The workflows are checked with [actionlint](https://github.com/rhysd/actionlint) 1.7.12.

If one of those doesn't work for you, please tell us.

```sh
ci/selftest.sh    # tries the scripts with made-up certificates. No Apple account, no Xcode, a few seconds
```

---

Made by [Roomier](https://roomier.dev/?from=github), Meridian 15 Ltd., Calgary, Canada. We rent out [a whole Mac mini M6 in Calgary that nobody else is on](https://roomier.dev/mac/order?for=day&from=github) to people who are tired of the queue: US$15 a day, US$59 a week or US$139 a month, and you only pay for the days you had it. It has 12 cores, 16 GB of memory and 245 GB of disk (130 GB free). You're a standard user on it, without `sudo`. This works just as well without one. Something wrong? hello@roomier.dev

[MIT License](LICENSE). We're not affiliated with Apple or GitHub. Xcode, TestFlight and iPhone are trademarks of Apple Inc. GitHub is a trademark of GitHub, Inc.

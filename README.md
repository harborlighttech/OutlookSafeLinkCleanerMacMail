# SafeLink Cleaner for Apple Mail

A Mail extension for macOS that shows the original links in your email in place of Outlook "Safe Links".

> **Status: early version.** The code has not yet been built and tried on a Mac. Expect to fix a compile error or two on the first build, and please open an issue with what you find.

## The problem

When your mailbox is hosted on Microsoft 365, Microsoft Defender rewrites the links in incoming mail. Every link is replaced by a long address on `safelinks.protection.outlook.com`, which checks the destination when you click and then forwards you there.

Say a colleague sends you this link:

```
https://docs.example.com/reports/2026/q4-summary?view=full#totals
```

By the time the message reaches Apple Mail, the link has become:

```
https://nam00.safelinks.protection.outlook.com/?url=https%3A%2F%2Fdocs.example.com%2Freports%2F2026%2Fq4-summary%3Fview%3Dfull%23totals&data=05%7C02%7Cyou%40example.org%7C0a1b2c3d4e5f60718293a4b5c6d7e8f9%7C11111111222233334444555555555555%7C0%7C0%7C639000000000000000%7CUnknown%7CTWFpbGZsb3d8eyJFbXB0eU1hcGkiOnRydWV9%7C0%7C%7C%7C&sdata=AbCdEfGhIjKlMnOpQrStUvWxYz0123456789%2BabcdEF%3D&reserved=0
```

The real destination is still in there, percent-encoded inside the `url=` parameter, followed by tracking data that includes your email address.

![A message whose link points to a long Safe Links address, with the real destination highlighted inside it](docs/images/problem-safe-link.png)

This causes a few everyday annoyances:

- You can't tell where a link goes by hovering over it.
- Copying a link, or forwarding the message, passes on the long address and your email address with it.
- Some links break, for example ones that depend on the part after `#`, or sites that reject the redirect.

## What SafeLink Cleaner does

When Mail displays a message, the extension finds each Safe Link, decodes the `url=` parameter, and puts the original address back. It works on both the plain-text and HTML versions of a message.

- Only the copy that Mail displays is changed. The message on the server keeps its Safe Links, so Outlook and your phone still show them.
- Nothing is sent anywhere. The extension runs inside Mail's sandbox and has no network access.
- Signed or encrypted messages and attachments are left untouched.

## Install

The images below are illustrations of each step, not captures from a real Mac. Your windows will look a little different depending on your macOS version.

You need macOS 12 or later.

### 1. Download the code and Apple's developer tools

In Terminal:

```
git clone https://github.com/harborlighttech/OutlookSafeLinkCleanerMacMail.git
cd OutlookSafeLinkCleanerMacMail
xcode-select --install
```

The last command installs Apple's Command Line Tools. If you already have them or Xcode, it says so and you can carry on.

![Terminal showing the clone, cd and xcode-select commands](docs/images/step1-download.png)

### 2. Build and install

```
./build.sh install
```

The script tests the link rewriting, builds the app with the Mail extension inside it, signs it for use on this Mac, and copies it to Applications.

![Terminal showing the build script's output, ending with "Installed"](docs/images/step2-build.png)

### 3. Let the app open once

The script opens SafeLink Cleaner when it finishes. This is how macOS learns about the extension. You can quit the app afterwards, but keep it in Applications.

![The SafeLink Cleaner window listing the steps to turn the extension on](docs/images/step3-app.png)

### 4. Turn the extension on in Mail

Quit and reopen Mail. Choose **Mail > Settings**, open the **Extensions** tab, and tick **SafeLink Cleaner**.

![Mail's Extensions settings with SafeLink Cleaner ticked](docs/images/step4-enable.png)

### 5. Open a message

Open a message that contains Safe Links. Hover over a link, or copy it, and you should see the original address.

![The same message, with the link now pointing to the original address](docs/images/step5-result.png)

## Troubleshooting

- **Mail has no Extensions tab, or SafeLink Cleaner isn't listed.** Open the app from Applications once more, then quit and reopen Mail. If it still doesn't appear, Mail may be refusing the local-only signature. Sign with a real certificate, which a free Apple ID in Xcode provides:

  ```
  SIGN_IDENTITY="Apple Development: you@example.com (TEAMID)" ./build.sh install
  ```

- **A message still shows Safe Links.** Close and reopen the message. Signed messages are skipped on purpose.

## Things to know

- **You skip Microsoft's check.** A cleaned link takes you straight to the destination without Defender's click-time scan. If your organisation requires Safe Links, ask your IT team before using this.
- **It uses Mail's "message security" hook.** That is the only place where a Mail extension can change what a message displays, so Mail may treat the extension as a security extension in its settings.

## Remove

Untick SafeLink Cleaner in Mail > Settings > Extensions, then delete **SafeLink Cleaner** from Applications.

## How it's organised

| Path | What it is |
| --- | --- |
| `Shared/SafeLinkRewriter.swift` | Finds Safe Links in a raw message and restores the original links |
| `Extension/` | The Mail extension that hands messages to the rewriter |
| `App/` | The small app that carries the extension |
| `Tests/main.swift` | Self-test that `build.sh` runs before building |
| `build.sh` | Builds, signs and installs everything |

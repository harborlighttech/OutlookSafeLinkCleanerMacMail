# SafeLink Cleaner for Apple Mail

A Mail extension (MailKit) that replaces Outlook "Safe Links"
(`*.safelinks.protection.outlook.com/?url=...`) with the original link when Mail displays a message.

## Install

1. Install Apple's developer tools if you don't have them: `xcode-select --install`
2. In Terminal, from this folder: `./build.sh install`
3. Quit and reopen Mail, then tick **SafeLink Cleaner** in Mail > Settings > Extensions.

If Mail does not list the extension, sign with a real certificate (a free Apple ID in Xcode is enough):
`SIGN_IDENTITY="Apple Development: you@example.com (TEAMID)" ./build.sh install`

## Notes

- Only the displayed copy changes; the message on the server keeps its Safe Links.
- Signed or encrypted messages and attachments are left untouched.
- Remove it by unticking it in Mail and deleting the app from Applications.

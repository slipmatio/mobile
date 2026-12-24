# Development

## Logs

The app logs every API call, sign-in step and error. On Android, use `adb logcat`. To see the log of
a connected iPhone, start the app from a terminal:

```bash
xcrun devicectl device process launch --console --terminate-existing \
  --environment-variables '{"OS_ACTIVITY_DT_MODE": "enable"}' --device <UDID> io.slipmat.mobile.dev
```

## Sandbox

Debug builds use <https://sandbox.sli.pm>, a public copy of the Slipmat API with fake data. You need no account and no
server of your own. Build the app, tap "Sign in with Slipmat", then select one:

- **New listener:** your own new account, in a few chats.
- **Test artist:** the artist Chrome Fromage, which all testers share. It is always live, with listeners who chat.

Everything in the sandbox is deleted each night. Then sign in again. Other testers can see what you write and upload.
Email, push notifications, song search and tips do not work there.

## Server URLs

Release builds use `https://api.slipmat.io`, sign in on `https://slipmat.io` and play the streams of
`https://frankie.slipmat.io`. To use other servers than the sandbox in a debug build, write their URLs to files that
Git ignores, then build:

```bash
echo "https://api.slipmat.io" > Sources/Slipmat/Resources/api-url.txt
echo "https://slipmat.io" > Sources/Slipmat/Resources/site-url.txt
echo "https://frankie.slipmat.io" > Sources/Slipmat/Resources/stream-url.txt
```

Release builds ignore these files.

## Push notifications

The app builds and runs without any keys, but then the Android app gets no push notifications. To
turn them on, download `google-services.json` of your Firebase project to
`Android/app/google-services.json`. Git ignores this file.

## Releases

To release a version, push the branch, and then a tag with its number, for example `v0.0.1`. Xcode
Cloud sends the iOS app to TestFlight, and `.github/workflows/release.yml` adds the APK to a GitHub
release. Both take the version from the tag, not from `Skip.env`. The APK needs a phone with a 64-bit
ARM processor.

If no iOS build starts, see [known issues](known-issues.md#xcode-cloud-can-miss-a-tag).

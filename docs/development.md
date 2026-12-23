# Development

## Logs

The app logs every API call, sign-in step and error. On Android, use `adb logcat`. To see the log of
a connected iPhone, start the app from a terminal:

```bash
xcrun devicectl device process launch --console --terminate-existing \
  --environment-variables '{"OS_ACTIVITY_DT_MODE": "enable"}' --device <UDID> io.slipmat.mobile.dev
```

## Server URLs

The app uses `https://api.slipmat.io`, signs in on `https://slipmat.io` and plays the streams of
`https://frankie.slipmat.io`. To use other servers in a debug build, on your machine or in CI, write
their URLs to files that Git ignores, then build. Without a file, the app uses the normal URL:

```bash
echo "https://api.example.com" > Sources/Slipmat/Resources/api-url.txt
echo "https://example.com" > Sources/Slipmat/Resources/site-url.txt
echo "https://stream.example.com" > Sources/Slipmat/Resources/stream-url.txt
```

Release builds ignore these files.

## Push notifications

The app builds and runs without any keys, but then the Android app gets no push notifications. To
turn them on, download `google-services.json` of your Firebase project to
`Android/app/google-services.json`. Git ignores this file.

## Releases

To release a version, push a tag with its number, for example `v0.0.1`. Xcode Cloud then sends the
iOS app to TestFlight, and `.github/workflows/release.yml` adds the APK to a GitHub release. Both
take the version from the tag, not from `Skip.env`.

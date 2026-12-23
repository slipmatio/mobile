# Slipmat

This is a free and open-source [Skip](https://skip.dev) dual-platform app project.

<!-- TODO: add iOS screenshots to fastlane metadata
## iPhone Screenshots

<img alt="iPhone Screenshot" src="Darwin/fastlane/screenshots/en-US/1_en-US.png" style="width: 18%" /> <img alt="iPhone Screenshot" src="Darwin/fastlane/screenshots/en-US/2_en-US.png" style="width: 18%" /> <img alt="iPhone Screenshot" src="Darwin/fastlane/screenshots/en-US/3_en-US.png" style="width: 18%" /> <img alt="iPhone Screenshot" src="Darwin/fastlane/screenshots/en-US/4_en-US.png" style="width: 18%" /> <img alt="iPhone Screenshot" src="Darwin/fastlane/screenshots/en-US/5_en-US.png" style="width: 18%" />
-->

<!-- TODO: add Android screenshots to fastlane metadata
## Android Screenshots

<img alt="Android Screenshot" src="Android/fastlane/metadata/android/en-US/images/phoneScreenshots/1_en-US.png" style="width: 18%" /> <img alt="Android Screenshot" src="Android/fastlane/metadata/android/en-US/images/phoneScreenshots/2_en-US.png" style="width: 18%" /> <img alt="Android Screenshot" src="Android/fastlane/metadata/android/en-US/images/phoneScreenshots/3_en-US.png" style="width: 18%" /> <img alt="Android Screenshot" src="Android/fastlane/metadata/android/en-US/images/phoneScreenshots/4_en-US.png" style="width: 18%" /> <img alt="Android Screenshot" src="Android/fastlane/metadata/android/en-US/images/phoneScreenshots/5_en-US.png" style="width: 18%" />
-->

## Building

This project is both a stand-alone Swift Package Manager module, as well as an Xcode project that
builds and translates the project into a Kotlin Gradle project for Android using the skipstone
plugin.

## Running

Xcode and Android Studio must be downloaded and installed in order to run the app in the iOS
simulator / Android emulator. An Android emulator must already be running, which can be launched
from Android Studio's Device Manager.

The project can be opened and run in Xcode from `Project.xcworkspace`, which also enabled parallel
development of any Skip libary dependencies.

To run both the Swift and Kotlin apps simultaneously, launch the "Slipmat App" target from Xcode. A
build phases runs the "Launch Android APK" script that will deploy the Skip app to a running Android
emulator or connected device. Logging output for the iOS app can be viewed in the Xcode console, and
in Android Studio's logcat tab for the transpiled Kotlin app, or using `adb logcat` from a terminal.

## Logs

The app logs every API call, sign-in step and error. On Android, use `adb logcat`. To see the log of
a connected iPhone, start the app from a terminal:

```bash
xcrun devicectl device process launch --console --terminate-existing \
  --environment-variables '{"OS_ACTIVITY_DT_MODE": "enable"}' --device <UDID> io.slipmat.mobile
```

## Server URLs

The app uses `https://api.slipmat.io` and signs in on `https://slipmat.io`. To use another server in
a debug build, on your machine or in CI, write its URLs to files that Git ignores, then build:

```bash
echo "https://api.example.com" > Sources/Slipmat/Resources/api-url.txt
echo "https://example.com" > Sources/Slipmat/Resources/site-url.txt
```

Release builds ignore these files.

## Push notifications

The app builds and runs without any keys, but then the Android app gets no push notifications. To
turn them on, download `google-services.json` of your Firebase project to
`Android/app/google-services.json`. Git ignores this file.

## Releases

To send a version to TestFlight, push a tag with its number, for example `v0.0.1`. The workflow in
`.github/workflows/release.yml` builds and uploads the app. It takes the version from the tag, not
from `Skip.env`.

## Testing

The module can be tested using the standard `swift test` command or by running the test target for
the macOS destination in Xcode, which will run the Swift tests as well as the transpiled Kotlin
JUnit tests in the Robolectric Android simulation environment.

Parity testing can be performed with `skip test`, which will output a table of the test results for
both platforms.

## License

Mozilla Public License 2.0

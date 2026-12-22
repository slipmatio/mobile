# Learnings

Problems that cost real time, and the fix that worked. Delete entries that go stale.

## Android: "build planning stopped due to build-tool plugin failures"

Skip hides the real error. To see it, run the `swift build` command from the Skip log again with
`-v`.

With Xcode 27 the real error was `unknown argument: '-target-arch-variant'`, then
`cannot find 'URL' in scope` in `SkipTranspile.swift`. Swift 6.3.3 cannot read the macOS 27 SDK, so
Skip's build plugin does not compile.

Fix: use Swift 6.4 or later. Always name the version, because Skip 1.9.27 picked 6.3 by default in
`skip create`:

```bash
skip android sdk install --version 6.4.4
```

This installs the matching host toolchain too.

## Android: "module compiled with Swift 6.3 cannot be imported by the Swift 6.3.3 compiler"

The host toolchain and the Android SDK must be the same version, patch number included. Compare
`skip android toolchain version` with `swift sdk list`.

## Android: "matched multiple SDKs"

Keep only one Swift Android SDK installed. Remove the old one with `swift sdk remove <name>`.

## Xcode build fails with "No connected Android devices or emulators"

The Xcode build also installs and launches the Android app, so it needs a running emulator. For an
iOS-only build, pass `SKIP_ACTION=none` as an `xcodebuild` argument, after the options. As an
environment variable before the command it has no effect, because `Darwin/Slipmat.xcconfig`
overrides it.

## iOS archive: "couldn't be removed because you don't have permission to access it"

The first `skip export` works and later ones fail. The cause is not confirmed. The likely one is
Finder, which writes `.DS_Store` files into the folder while Xcode deletes it. Delete the folder
before each new archive. If `rm` says "Directory not empty", run it again:

```bash
rm -rf ".build/Darwin/DerivedData/Build/Intermediates.noindex/ArchiveIntermediates/Slipmat App"
```

## Names

- The app and the Swift module are `Slipmat`. The folder and the Swift package are `mobile`.
- `PRODUCT_NAME` in `Skip.env` must match the Swift module name.
- The bundle ID `io.slipmat.mobile` is the same as in the old iOS app, so installing one replaces
  the other.

## Android: "SSL certificate problem: unable to get local issuer certificate"

A debug API server with a private CA needs that CA in the emulator's system store. Swift networking
ignores CAs that the user installs in Android settings. Use a `google_apis` image, because
`adb root` does not work on a Play Store image. The change is lost at reboot:

```bash
adb root
adb push root.crt /data/local/tmp/$(openssl x509 -subject_hash -noout -in root.crt).0
cat > ca.sh <<'EOF'
CERTS=/apex/com.android.conscrypt/cacerts
mkdir -p /data/local/tmp/ca && cp $CERTS/* /data/local/tmp/*.0 /data/local/tmp/ca/
mount -t tmpfs tmpfs $CERTS
cp /data/local/tmp/ca/* $CERTS/
chmod 755 $CERTS && chmod 644 $CERTS/*
chcon -R u:object_r:system_security_cacerts_file:s0 $CERTS
EOF
adb push ca.sh /data/local/tmp/
adb shell 'for p in 1 $(pidof zygote64); do
  nsenter --mount=/proc/$p/ns/mnt sh /data/local/tmp/ca.sh; done'
```

Then restart the app.

## Android: only the release build fails, with "Missing class" in `minifyReleaseWithR8`

Debug builds do not shrink code, so they never show this. If the missing class is only an
annotation, add a `-dontwarn` rule to `Android/app/proguard-rules.pro`.

## Android: `Text(date, style: .time)` is an hour off

Seen with the time zone Europe/Helsinki in winter. Use
`Text(date.formatted(date: .omitted, time: .shortened))`.

## iOS device build hangs without output

`codesign` waits for a keychain password dialog on the screen of the Mac, and Xcode opens one dialog
for each framework. Before the build, sign one scratch file with `codesign`: that opens at most one
dialog. The user must answer it with "Always Allow".

## Android: content runs over the screen edges and ignores its padding

`.frame(maxWidth: 480)` on a narrower screen makes the content 480 wide. Android does not clamp it
to the screen as iOS does. Use `maxWidth: .infinity` with padding.

## Android: a chevron in each list row

Skip draws it in every `NavigationLink` in a `List`, and `.buttonStyle(.plain)` does not remove it.
Use a `Button` that appends to the path of the `NavigationStack`.

## Android: huge tab icons

Skip shows an SVG image in `tabItem` at the wrong size. Make the image resizable, with a frame of 16
points: Skip then scales it by 1.5. On iOS, the icon must stay a plain image.

## Crash in `_swift_reportExclusivityConflict`

`state?.count = count + 1` crashes if `count` reads the same `@Observable` property. Change a local
copy, then assign it.

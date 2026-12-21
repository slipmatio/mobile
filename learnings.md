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

# Known issues

## Android

### An open row of the chat list can act on the wrong chat

If the first row is swiped open when another chat takes its place, the row stays open, and its
buttons act on the new chat. This happens when the pins change on another device. For the cause, see
"Android: a row that moves to the top of a list is not visible" in `learnings.md`.

### The chat list moves by one row when the pins change on another device

This happens when the second chat is the first visible one, and the user unpins the first chat on
another device.

### A chat shows old messages for a moment when it opens

The oldest loaded messages are visible for about 0.5 s in a debug build. Then the chat shows the
correct place.

### The APK is very large

The APK of 0.0.6 has 559 MB. In 0.0.5, 96 % is native code: 163 to 181 MB for each of `arm64-v8a`,
`armeabi-v7a` and `x86_64`. It is stored without compression and with its symbols.

To study:

- **One APK for each architecture.** Phones need no `x86_64`.
- **Remove the symbols.** `keepDebugSymbols` in `Android/app/build.gradle.kts` keeps them. Without
  them, the `arm64-v8a` libraries of 0.0.5 have about 87 MB. Nobody has tested if the app still
  works.
- **Compress the libraries** with `useLegacyPackaging`. In a ZIP, the 87 MB become 32 MB. The
  installation then takes longer.

## iOS

### A new message moves the list down in a short chat

In a chat with only a few messages, the list moves down by the height of the title bar. It stays
there until the user touches it.

### Message bubbles have empty space above very large text

This happens with the very large text sizes of the system.

## Releases

### Xcode Cloud can miss a tag

Sometimes no iOS build starts for a new tag, and there is no error. On GitHub, the check suite of
Xcode Cloud stays queued and has no check run. A build normally starts in less than a minute.

The cause is unknown. Other projects have the same problem:
[herdr-sheepdog](https://github.com/kccarlos/herdr-sheepdog/pull/904),
[mensa-app](https://github.com/wksolution/mensa-app/pull/5) and
[a thread on the Apple forum](https://developer.apple.com/forums/thread/842607).

- **Before:** push the branch first, and the tag in a second push. Xcode Cloud missed `v0.0.4`, which
  was pushed together with the branch. This is not proven to be the cause.
- **After:** release the next version, or start the build of the tag in App Store Connect. To push the
  same tag again helped herdr-sheepdog, but not `v0.0.4`. It also starts the Android release again.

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
`adb root` does not work on a Play Store image. The change is lost at reboot.

First make sure that you have the correct CA. This must print `Verify return code: 0 (ok)`:

```bash
openssl s_client -connect <host>:443 -CAfile root.crt < /dev/null
```

Then install it:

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

`maxHeight` has the same problem: Android cuts off both ends of a scroll view that gets less room,
and the user cannot scroll to them. Limit the height with a `GeometryReader`.

## Android: a pushed screen shows the screen that was there before

Skip tells the values in the path of a `NavigationStack` apart by their `id`, or else by their
description. An enum case that holds a class has the same description for each object. Make the type
of the path `Identifiable`.

## Android: a chevron in each list row

Skip draws it in every `NavigationLink` in a `List`, and `.buttonStyle(.plain)` does not remove it.
Use a `Button` that appends to the path of the `NavigationStack`.

## Android: a gap where a list leaves out a section

Skip makes an empty section for an `if` without a result between two sections of a `List`. Put the
sections in a `ForEach` over those that have content.

## `listRowInsets` does nothing

It has no effect inside the label of a `Button`. Put it on the button.

## Android: huge tab icons

Skip shows an SVG image in `tabItem` at the wrong size. Make the image resizable, with a frame of 16
points: Skip then scales it by 1.5. On iOS, the icon must stay a plain image.

## iOS: a dropped list row moves twice on the screen

Seen on iOS 27.0 with `onMove`. The data is correct, but the list shows the move applied two times
until the app restarts. The cause is unknown. Wrap the row in `AnyView`. A condition around the row
also works. These do not help: a stack around the row, or the list without `.animation`,
`.swipeActions`, `.moveDisabled` or `.overlay`.

## A SwiftUI bug does not show in a small test app

Test in the real view. Put all variants of it in one build, and choose one with a launch argument:
`xcrun simctl launch <UDID> io.slipmat.mobile.dev -v A` sets the `UserDefaults` key `v` to `A`. Give
each variant its own `List`, because a `switch` around a row can hide the bug.

## A scripted drag does not move the list row

- iOS: use `axe drag` with `--hold 0.8 --duration 1`, about 4 seconds after the app starts.
- Android: `adb shell input draganddrop` scrolls the list. Send `input motionevent DOWN`, wait 0.9
  seconds, then send `MOVE` events in steps of 8 px. Steps of 28 px also scroll the list.

To compare the rows before and after, read them as text with `axe describe-ui` or
`adb exec-out uiautomator dump /dev/tty`.

## Android: a row that moves to the top of a list is not visible

The list keeps the first visible row in place, so the new first row is above the screen until the
user scrolls up. In a test, scroll to the top before you read the rows.

If the rows that change are the first ones, give the first row a fixed ID. The list then stays at the
top. The row keeps its state when its content changes, so a row that is swiped open stays open.

An empty row with a fixed ID above them also works, but it leaves a gap. Skip makes each row at least
48 points high.

## The visible rows jump when a row above them comes or goes

A `ScrollView` on iOS does not keep its place, also not with `scrollPosition(id:)`. A `List` does,
on both systems.

## Android: a list is empty for a moment when a row takes the place of another

Skip removes the old row at once and fades in the new one. Give both the same ID, so that the row
stays and only its content changes.

## Crash in `_swift_reportExclusivityConflict`

`state?.count = count + 1` crashes if `count` reads the same `@Observable` property. Change a local
copy, then assign it.

## `ScrollViewProxy.scrollTo` does nothing, or stops at the wrong place

- An optional ID, such as `messages.last?.id`, never matches the ID of a row. Unwrap it first.
- An animated scroll through a `LazyVStack` can stop before the end, because the heights of the rows
  in between are not known. Scroll without animation.
- Android: in `onAppear` of the scroll view there are no rows yet, and the call is lost. Call it
  when the first row appears.
- Android: rows added above during the scroll move the target. Load older rows after it.
- iOS: from the end of a long `LazyVStack`, a scroll to a row far above lands at the end again. Only
  the heights of the last rows are known. Start the list at its top, with
  `defaultScrollAnchor(.top, for: .initialOffset)`, and scroll down from there.
- With `anchor: .top`, the first scroll can miss the row or go past the end. Correct it once when
  the row appears, as in `MessageList`. Timed retries move the rows while the user reads. Never
  repeat a scroll to the top from `onScrollGeometryChange`: each scroll changes the estimates,
  and the layout never ends.

## Android: a new row changes its height after the first layout

With a `Spacer` beside a text in an `HStack`, the first layout ignores the `Spacer`, and the text
wraps one frame later. A list that scrolled to the row then cuts off its last line. Use padding and
`frame(maxWidth: .infinity, alignment:)`.

## Android: the first button in a row takes the whole width

This happens now and then if the label of each button has `maxWidth: .infinity`. Give the buttons an
exact width.

## Android: a small photo has rough edges

Skip keeps one size of each photo URL in memory. If a larger view shows the same URL, the small view
gets the large photo and scales it down badly. Use another file for each size, as `Artwork` does. If
there is only one file, give the larger view another URL, as `forLargeView` does.

## iOS: a button does nothing

A picture near it can take the touch, and also stop a list from scrolling. `clipped` and `clipShape`
hide the part of a view that is outside its frame, but that part still takes touches. Use
`allowsHitTesting(false)` on a picture that is larger than its frame.

## iOS: the keyboard closes when a list gets its first row

If an `if` chooses the view below `safeAreaInset` or `safeAreaBar`, a change makes the view in the
bar again, and its text field loses the focus. Put the `if` in a stack.

## iOS: the keyboard covers the text field after the user goes back

The keyboard was open when the next screen came. It opens again with the old screen, which does not
move. Call `Keyboard.close()` before you push.

## `axe`: "The input was refused"

`axe` 2.3.0 cannot tap on a simulator with iOS 17.4. For a small iPhone, make an iPhone SE (3rd
generation) with the newest runtime: `xcrun simctl create`.

## `axe describe-ui` returns only an empty application

The main thread of the app is busy, often in an endless layout. Look at its CPU use with `ps`, and
find the code with `sample <pid>`. A screenshot does not show the problem.

## `onScrollGeometryChange`: the container is smaller than the screen

`containerSize` leaves out the insets of the bars. For the visible bottom, use
`visibleRect.maxY - contentInsets.bottom`. On Android the action does not run for the first
geometry, only for changes.

## Android: `no platform SQLiteCLibrary available`

`SkipSQL` uses the SQLite of the system, which native Swift cannot reach on Android. Import
`SkipSQLPlus` and pass `configuration: .plus`. It compiles its own SQLite, so the first Gradle build
installs the NDK and CMake and takes several minutes.

## The messages move when something appears above the list

An inset of the safe area or a changed `contentMargins` moves all rows. Lay the new view over the
list, and add its height as padding to the first row, which is usually off screen. On iOS, first set
the scroll anchor for size changes to `.bottom`, and change the padding in a later update.

A changed inset also loses the place where the list opens. Measure the view before you make the
list.

## iOS: a list with `defaultScrollAnchor(.bottom)` opens above the end

While a `LazyVStack` opens, its height is an estimate, and the bars change the insets later. SwiftUI
corrects the position for the content, but not for the insets. For a moment the list also shows its
first row, so `onAppear` runs there.

- Until the user scrolls, correct the distance to the end in both directions. A negative distance
  can leave a gap above the composer. Exclude the free space in lists shorter than the viewport.
  Use `onScrollPhaseChange` to know who scrolls.
- Before the first row loads more rows, wait a moment in `task`, which ends when the row disappears.

## Android: a view appears without its transition

Skip animates the children of a stack only if all of them have an ID, so add `.id` after
`.transition`. The stack then also resizes with a delay: a child that gets smaller stays at the old
place for 0.3 seconds. Give the child a frame that keeps its size, such as `maxHeight: .infinity`.

## Android: a part of a view disappears while it fades

Android draws a view with an opacity below 1 into a layer of the size of its frame, and cuts off the
rest. A background with `ignoresSafeArea` is outside the frame. Make the frame itself large enough:
put `ignoresSafeArea` on the container, and add the height of the bars as padding.

## Android: "passing non-escaping parameter 'p_1' to function expecting an '@escaping' closure"

The error is in a `_Bridge.swift` file. A type in an `#if SKIP` block has a closure property and no
`init`. Write the `init`, with `@escaping`.

## Android: an `async` function crashes: "Unexpectedly found nil" in a `_Bridge.swift` file

It compiles, and crashes at the first call of an `async` function of an internal type in an
`#if SKIP` block. Kotlin changes the name of the function that Skip makes for it. Use an `@escaping`
closure for the result, as `PhotoCache.load` does.

## iOS: the layers of a view show through each other while it fades on glass

`compositingGroup` does not help inside `glassEffect`. Use `drawingGroup`.

## iOS: a menu or an avatar in a glass bar

- A `Menu` inside a view with `glassEffect` turns that whole view into the menu when it opens. Put
  the menu in an `overlay` after `glassEffect`.
- Do not put a `Menu` and other glass with `interactive()` in one `GlassEffectContainer`. The glass
  takes the taps on the menu items that lie over it: the item lights up, and nothing happens.
- A part of a `safeAreaBar` that is not glass makes iOS blur the end of the content behind the bar,
  also in lists that lie over that content. `scrollEdgeEffectHidden(true, for: .bottom)` stops it.
- A menu shows only an `Image` as an icon, no other view. Draw the view with `ImageRenderer`.

## Android: a text field loses the focus

It happens when an `if` before the field in the same stack adds or removes a view: Skip then makes
the field again. Put the `if` in a stack of its own, which is always there.

## Android: a text field misses every second letter

With Gboard open, run `adb shell input text abcdefghij`. If letters are missing, check
`adb logcat -s ImeTracker:I` for `ATTACH_NEW_INPUT` after each letter. The field can keep focus
while the keyboard reconnects. See `OutputTransformation` in `AndroidComposerField`.

## Android: "Unresolved reference 'UIApplication'" in generated Kotlin

`UIApplication.shared.androidActivity` comes from SkipUI. Add `import SwiftUI` to the file with the
`#if SKIP` block.

## Android: SwiftUI layouts and modifiers that Skip does not have

`AnyLayout`, `accessibilityHint`, `phaseAnimator`, `contentTransition`, `monospacedDigit`, a range in
`lineLimit` and a `Picker` in a `Menu` do not compile or do not work. Use `if` with two stacks in
place of `AnyLayout`, and buttons in the `Menu`. A change of the colors of a gradient does not animate: put two gradients on each other and
change their opacity.

## Android: a view has a second copy of itself behind it

Skip's `shadow` draws the whole view again as the shadow, with its text and photos. Put the shadow
on a plain shape in the `background`.

## Android: a view does not change when its store changes

The file of the `@Observable` class needs `import SkipFuse`. `import Observation` alone compiles, but
Android then does not see the changes.

## Android: "Private views cannot be bridged to Android"

A `View` struct cannot be `private`. A private property or function that returns a view can.

## iOS: parts of a repeating animation drift away

A view that moves while a `repeatForever` animation starts inside it repeats that move too. Add
`geometryGroup()` to the animated view.

## iOS: crash "No Observable object of type ... found" when a sheet opens

A sheet gets only the environment that is set outside `.sheet`. Put `.environment` after `.sheet`.

## iOS: a list with thousands of rows opens slowly

If the content of a `ForEach` is a `switch` or an `if`, `List` makes all rows to count them. Put the
content in a stack, so that each element is one view.

## iOS: a long `List` does not scroll smoothly

`List` makes and measures the views of each new row, which takes longer than one frame. Use
`SongTable`. In 12 fast swipes through 29,000 songs, `List` had 108 late frames and `SongTable` none.

## iOS: a SwiftUI view in a table cell moves near the bars, or its row is too high

`UIHostingConfiguration` keeps the view inside the safe area. Use a `UIHostingController` with
`safeAreaRegions = []`.

The row then does not follow a change of the height, also not with `sizingOptions`. Call
`invalidateIntrinsicContentSize()` on the cell when the height changes: see `HostCell`.

## `Date.formatted(.iso8601.time(...))` leaves out the date

Each call on `.iso8601` selects a field, and the text has only the selected ones. For a full
timestamp with fractions, use `Date.ISO8601FormatStyle(includingFractionalSeconds: true)`.

## `axe tap` does not change a `Toggle`

The touch is too short. Use `axe touch --down --up --delay 0.15`.

## Test a push notification without Apple or Google

- iOS: `xcrun simctl push booted io.slipmat.mobile.dev payload.json`. This does not start a notification
  service extension, so only a push from Apple shows the photo of the sender.
- Android: send the data to the receiver of Firebase, after `adb root`. The app must be closed with
  `am kill`, because Android sends nothing to an app after `am force-stop`.

  ```bash
  adb shell am broadcast -a com.google.android.c2dm.intent.RECEIVE \
    -n io.slipmat.mobile/com.google.firebase.iid.FirebaseInstanceIdReceiver \
    --es google.message_id 1 --es title Test ...
  ```

  With the action `com.google.firebase.messaging.NEW_TOKEN` and `--es token <token>`, the app gets a
  new token. `am startservice` does nothing, because the service ignores the intent.

## iOS simulator: `openNotificationSettingsURLString` opens the wrong page of the Settings app

The Settings app of the simulator has no list of notifications, so it stays on the page
where it was. The page of the app is in Settings, Apps.

## iOS: the app crashes when the user taps a notification

`Call must be made on main thread`: the `async` variants of the `UNUserNotificationCenterDelegate`
methods answer iOS from another thread. Use the variants with a completion handler.

## Android: "This type has a constructor, so it must be initialized here"

A transpiled class with a Kotlin superclass needs its own `init` that calls `super.init()`.

## Android emulator: a video shows only its top left corner

Seen with an HLS stream that has several qualities. With one quality, the picture is correct. The
likely cause is the video decoder of the emulator. Not checked on a real phone.

## Android: `statusBarHidden` does nothing on a full-screen cover

The cover is a window of its own, and Skip changes only the window of the activity. Hide the bars of
the `DialogWindowProvider` above `LocalView.current`: see `SystemBars`.

In Kotlin code, write `WindowInsetsCompat.Type` with its full package name. Otherwise Skip reads
`Type` as Swift, and the build fails with "Unresolved reference 'companionObjectInstance'".

## Android: a view keeps its empty space after a rotation

`.frame(maxHeight: isWide ? .infinity : nil)` keeps the large height when the value goes back to
`nil`. Give `.frame(height:)` a number in both cases.

## Android: the safe area does not show the keyboard on a full-screen cover

The keyboard makes the page smaller instead, so a portrait page can look like a landscape page. The
bottom inset keeps its size and becomes empty space above the keyboard. Read the keyboard and the
orientation from Compose: see `WindowState`.

## iOS simulator: a copy of the app with another bundle ID deletes the saved sign-in

The simulator build has no entitlements, so all copies share one Keychain item. When the copy uses another server, the
server refuses the key and the app deletes it. Sign in again in the first app after the test.

## Simulator and emulator: the microphone hangs until macOS allows it

At the first recording in the iOS simulator, macOS shows a microphone question of its own, and `AVAudioRecorder` hangs
until somebody answers it. The Android emulator hangs in the same way, and can crash. While its question is open, the
simulator cannot record either.

Start the emulator with `-no-audio`: it then records silence and macOS does not ask. After a crash, it waits for an
answer about the crash report. `-crash-report-mode never` prevents that.

## Android: an overlay blocks all touches, also with `allowsHitTesting(false)`

Skip's version of the modifier takes the touches itself, and shares them only with direct siblings in Compose, which the
wrappers of an overlay are not. Leave the modifier out: a view without gestures does not take touches.

## Android: "empty/missing DT_HASH/DT_GNU_HASH" when a library loads

Older Swift SDKs had libraries that broke when Gradle removed their symbols. The app template of Skip
therefore has `keepDebugSymbols.add("**/*.so")`, which doubles the size of the libraries. Swift 6.4.4
works without it. If the error comes back after an upgrade, keep the symbols of only the library that
the error names.

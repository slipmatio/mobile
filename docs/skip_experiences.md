# Skip: production experiences and engineering notes

A condensed evaluation reference based on firsthand developer reports, published apps, public source
code and upstream contributions. Reports reviewed in December 2026.

## Architecture choices

- **Skip Lite:** transpiles Swift into Kotlin. Easier inspection of the generated code and direct
  Kotlin/Compose integration, but introduces Swift language and Foundation compatibility
  restrictions.
- **Skip Fuse:** compiles Swift natively for Android, with generated JNI bindings to Kotlin and
  Compose. Broader Swift compatibility, but bridging, debugging, object lifetime and binary-size
  considerations.
- **Shared logic, separate UI:** use compiled Swift for models, networking, domain logic and view
  models; write Android UI directly in Compose. This is the approach used by Polymarket, not a fully
  shared SwiftUI UI.
- Both Lite and Fuse can be used within the same project, per module. Skip's SwiftUI support on
  Android is implemented through Compose.

References: [Fuse vs Lite](https://skip.dev/docs/status/),
[Mixed modes](https://skip.dev/docs/modes/),
[Supported SwiftUI APIs](https://skip.dev/docs/modules/skip-ui/).

## Key findings from shipped applications

### Maxi80 — Sébastien Stormacq (mixed Lite/Fuse)

An established radio streaming app rebuilt for eight Apple/Android targets in two months, with
approximately 9,300 lines of Swift, 5,300 lines of tests and 820 lines of handwritten Kotlin.

- Shared model, networking and UI worked well; platform audio playback uses AVPlayer and ExoPlayer
  respectively.
- Unsupported modifiers, SF Symbols and dark-mode colors caused UI bugs.
- Android media sessions, live-stream pause behavior and rotation required platform-specific work.
- Shadows on album covers cost 115 ms/frame on a budget Android phone.
- Gradle incremental builds sometimes failed to re-transpile changed Swift.
- Release-only crash caused by R8 removing a class referenced through the bridge; fixed with a
  ProGuard keep rule.
- Robolectric testing did not work in this project.
- Swift/Kotlin reactive binding limitations were worked around with callbacks.

Verdict: would use Skip again, but Android knowledge was indispensable. AI-assisted development was
significantly harder on Android than iOS.

[Developer write-up](https://stormacq.com/2026/08/14/one-swift-codebase-for-ios-and-android-with-skip/)
| [Complete source code](https://github.com/maxi80-com/maxi80-app) |
[Google Play](https://play.google.com/store/apps/details?id=com.stormacq.android.maxi80)

### Budget Flow — Fabian Hasse (Lite)

Established commercial expense tracker. The solo developer spent roughly a year part-time migrating
the UIKit UI to SwiftUI and adding Android.

- Recreating Core Data's API on Android performed poorly with large datasets. Shared repository
  protocols and DTOs solved the architectural problem; persistence remains Core Data/CloudKit on
  Apple and SkipSQL (SQLite) on Android.
- Charting uses Swift Charts on Apple and Vico on Android.
- Android lists stuttered during synchronous image decoding; switched to asynchronous loading with
  Coil.
- Reducing temporary allocations, fetching less data and doing aggregation in SQL helped
  garbage-collection pauses.
- Shared logic tests worked across platforms.
- Layout, memory retention, localization, notifications and other gaps required direct contributions
  to Skip itself.

Verdict: worthwhile; the developer expects substantially less duplicated feature work. Hasse is now
a Skip maintainer.

[Detailed architecture and migration](https://budget-flow.app/migration-to-swiftui-and-skip/) |
[Developer Q&A](https://www.reddit.com/r/swift/comments/1y4dzda/from_uikit_and_storyboards_to_swiftui_and_android/)
| [Actual merged list performance fix](https://github.com/skiptools/skip-ui/pull/575) |
[App Store](https://apps.apple.com/app/id1640091876) |
[Google Play](https://play.google.com/store/apps/details?id=app.budgetflow)

### Polymarket — mobile engineering team (compiled Swift, native Compose UI)

Approximately 170,000 lines of production Swift and more than 120 shared view models. Android
listing has over one million downloads (not necessarily all of the Skip-powered version).

- Platform payment, storage, notifications, analytics and authentication implementations sit behind
  shared Swift protocols.
- Migrated Combine-driven view models toward Observation and Swift Concurrency. Android-facing APIs
  wrap remaining publishers as async streams.
- Compose's object retention conflicted with expected Swift view model lifetimes, producing stale
  state and lingering WebSocket subscriptions.
- Custom Compose navigation, sheets and view model holders manage scopes.
- Export shared Swift modules as AARs using `skip export`, then sync Gradle. This adds friction to
  iteration from Android Studio.
- No Swift breakpoints in Android Studio in the reported workflow.
- Approximately 50 MB added to Android download size; closure bridging was difficult.

Verdict: strongly positive. Polymarket is a Skip sponsor. This case is evidence for sharing Swift
logic, not for shipping shared SwiftUI screens.

[Engineering report](https://forums.swift.org/t/our-android-app-is-written-in-swift/88778) |
[Comparable public lifecycle/navigation implementation](https://github.com/theleftbit/BSWInterfaceKit/tree/develop/Sources/BSWInterfaceKit/Skip)
| [Google Play](https://play.google.com/store/apps/details?id=com.polymarket.android)

### MoDooLuck — ChangKyu Park / TalQ (Lite)

Experienced iOS developer shipped an app with 7,234 lines of Swift and no manually written Kotlin
files, but 78 platform conditionals in 14 files.

- Unsupported SwiftUI modifiers (e.g. `.safeAreaInset`, `.contentShape`) and Foundation APIs
  required workarounds at the versions he tested.
- Some tuple patterns, generic views and string operations required rewrites. Reading the transpiled
  Kotlin was necessary for diagnosis.
- Ads, consent and analytics needed platform-specific integration.
- Shared recommendation and search tests passed in both environments (including Robolectric on
  Android), despite platform UI differences.

Verdict: undecided whether to choose Skip again. The product shipped but had few users and no
meaningful revenue at the time of writing. He cautions against complex custom drawing, brand-new
SwiftUI APIs and avoiding Kotlin entirely.

[Detailed report (author's free-reading link)](https://medium.com/@talq44/i-shipped-swiftui-to-google-play-without-writing-kotlin-here-are-the-78-places-it-pushed-back-76e07cccfb24?sk=7feaba0c4a2526aba20a4429d681ce6a)
| [App Store](https://apps.apple.com/app/id6817330865) |
[Google Play](https://play.google.com/store/apps/details?id=com.jakeun.modooluck)

### Other reports

- **The Left Bit / Pierluigi Cifani:** three Play Store apps using Swift libraries in 2025. Reported
  faster delivery, but bridging limitations, Foundation bugs, log-only debugging and a release-mode
  compiler crash requiring a debug build of a shared module. Approximately 40 MB extra download size
  in their case. Later became a Skip maintainer.
  [Swift Forums report](https://forums.swift.org/t/thoughts-on-swift-for-android/80961) |
  [Technical interview](https://www.swifttoolkit.dev/posts/dc-pier).
- **RSPNDR / Gavyn Holt:** released a commercial security dispatch app; added support for
  silent/data-only Firebase push notifications upstream. Holt is now a Skip maintainer.
  [Merged implementation](https://github.com/skiptools/skip-firebase/pull/97) |
  [Google Play](https://play.google.com/store/apps/details?id=io.rspndr.app).
- **Aleksa Simic / Aetherius:** tried early Skip for two weeks and rejected it in favor of their
  established Kotlin Multiplatform stack. The Polymarket result prompted interest in re-evaluating
  it.
  [Firsthand LinkedIn post](https://www.linkedin.com/posts/aleksa-simic-10bba5182_did-you-know-that-the-polymarket-android-activity-7495396557681496064-Xf3U).
- **fromKK:** reported Firebase type mismatches, unsupported features and scrolling differences
  during development; later shipped a Skip-built task app. These are older (2025) technical
  observations. [Pitfalls](https://zenn.dev/fromkk/articles/0e0982646f7cd7?locale=en) |
  [Published app](https://apps.apple.com/app/id6758517404).

## Practical implications for a Skip codebase

### Architecture and dependencies

- Isolate shared models, networking, state and business logic in SPM packages. Avoid imports of
  Apple-only SDKs in shared modules.
- Prefer protocols, dependency injection and platform-neutral DTOs at boundaries. Implement platform
  services separately when appropriate.
- Prefer Observation and Swift Concurrency for shared reactive state; explicitly manage view model
  lifetimes and cancellation on Android.
- Use Lite where Kotlin interoperability is valuable and Fuse where full Swift compatibility
  matters. Evaluate both with real dependencies.
- Verify API support in the current documentation, rather than assuming that an API available in
  SwiftUI works identically on Android.
- Keep conditional code at well-defined boundaries when practical. Platform-specific views can
  expose the same interface to shared callers.

### Testing and debugging

- Build and run both targets in CI whenever shared code changes.
- Exercise shared logic tests on Android as well as Apple platforms. Robolectric can be useful but
  did not work in every reported project.
- Test actual release APKs with shrinking enabled; debug builds can hide R8-related crashes. Inspect
  generated Kotlin and use Android logs, profiling, and device debugging.
- Investigate stale Gradle output if a Swift change appears to have no effect.
- Test on a lower-end physical Android device, not only an emulator. Profile allocation pressure,
  scrolling, animations and recomposition.
- Test view model teardown, rotation, backgrounding, restored state, notifications, and long-running
  subscriptions.
- Expect some native Android knowledge even when the code is primarily Swift. Coding agents are not
  substitutes for checking runtime behavior.

### Evaluation checklist

Use a representative vertical slice rather than a trivial prototype:

- [ ] Compile actual Swift dependencies and exercise the JNI boundary.
- [ ] Build a representative complex screen, including navigation,
      scrolling, animation, symbols, and localization.
- [ ] Implement authentication, persistence and required SDK integrations.
- [ ] Check platform-specific lifecycle, permission and background behavior.
- [ ] Measure cold startup, memory, scroll performance and download size.
- [ ] Build, shrink, sign, install and test production Android artifacts.
- [ ] Verify shared tests, CI and a usable Android debugging workflow.
- [ ] Determine whether the team can patch and maintain missing APIs.

## Code and implementation references

### Apps and components to study

- [Maxi80](https://github.com/maxi80-com/maxi80-app): complete shipped mixed-mode app, with platform
  media integrations and tests.
- [BSWInterfaceKit Skip components](https://github.com/theleftbit/BSWInterfaceKit/tree/develop/Sources/BSWInterfaceKit/Skip):
  Swift view model ownership, navigation and sheets. Similar to Polymarket's implementation.
- [Skip sample apps](https://skip.dev/docs/samples/): framework-specific examples, not independent
  production evidence.

### Upstream fixes

- [SkipUI list performance](https://github.com/skiptools/skip-ui/pull/575): large lists and state
  retention, from Budget Flow.
- [Firebase silent push](https://github.com/skiptools/skip-firebase/pull/97): extends an integration
  library, from RSPNDR.
- [Android localized plurals](https://github.com/skiptools/skip-android-bridge/pull/39): platform
  Foundation and localization compatibility.

### Skip internals

- [SkipUI](https://github.com/skiptools/skip-ui): the SwiftUI compatibility layer on Android.
- [SkipFuse](https://github.com/skiptools/skip-fuse): compiled Swift interoperability.

## Evidence limitations

The reports establish that Skip can ship real products, including substantial commercial apps. They
do not establish average development time savings, crash rates, long-term maintenance costs or
universal SwiftUI compatibility. Several successful adopters are sponsors or maintainers. Reported
bugs and unsupported APIs are version-specific; check current support and reproduce issues before
treating them as current limitations.

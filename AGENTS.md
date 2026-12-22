# Slipmat Mobile

Open-source Slipmat.io app for iOS and Android, built with [Skip Fuse](https://skip.dev).

## Status

Pre-alpha.

- [x] Authentication
- [ ] Chat
  - [x] Channel list
  - [x] Message history, live messages, sending
  - [x] Channel info
  - [x] User profiles
  - [x] @-complete
  - [x] Embeds / rich messages
  - [x] Photo uploads
  - [x] Slash commands
  - [ ] Artist chat header
  - [ ] Post as Artist/User for artist channels
- [ ] Events
  - [ ] Upcoming / live event list
  - [ ] Song requests
    - [ ] Browse / search songs
    - [ ] Request a song
    - [ ] Send a shoutout
  - [ ] Live event page
- [ ] Homepage feed
- [ ] Community

## Working Agreement

- Read `learnings.md` before you build, or change the toolchain or project settings.
- This repo is public. Never add secrets, or code and details from any private repos. Keep all
  private / local docs, research, anything that doesn't belong to a public repo in `local/`

Read `AGENTS.local.md` for important instructions for the current environment.

## Coding Guidelines

- No unneeded complexity or unnecessary defensive coding; always strive for simplest and most
  meaningful possible architecture.
- Every added comment or docstring must be justified: **why**-comments for decisions the code can't
  show. Trivial comments that restate the code are **forbidden**. If you can't justify it, don't
  write it.
- One fact lives in exactly one place. Never duplicate the same explanation across files — refer to
  the other module, component, or function by name, never by line number.
- Every test is a permanent cost: add one only if breaking the code makes it fail and no existing
  test already would. Test whole user-facing flows, never Skip, SwiftUI or Foundation; fake only
  system boundaries; regression tests must fail before the fix.
- Touching tests means pruning them: delete low-value ones, merge duplicates, report the delta
  ("added 2, removed 3").
- Relevant documentation that doesn't belong within the code should live in `docs/`.

## Commands

Run from the repo root.

```bash
# QA: quick compile check
skip android build --arch aarch64

# Debug build, install and start: booted simulator, running emulator
scripts/run-ios.sh
scripts/run-android.sh

# Full iOS build
xcodebuild -workspace Project.xcworkspace -scheme "Slipmat App" \
  -destination "generic/platform=iOS Simulator" build SKIP_ACTION=none

# Full Android release build
gradle -p Android assembleRelease
```

**NEVER run a full build without a good reason.** They take minutes.

## Post-Task Checklist

Check when the full task is finished, not after every user message.

- [ ] QA passes.
- [ ] Tests are properly gardened. Provide compelling justification for every added new test.
- [ ] After substantial and non-trivial code changes and QA, review the entire discussion and work
      done and update `learnings.md` if necessary. Don't waste time on this for minor or simple
      tasks where nothing notable happened.

Always report that you have followed this checklist after you complete any meaningfully large task
that requires things like testing.

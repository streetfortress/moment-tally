# Moment Tally — working in this repo

Repo-specific context for agent sessions. The global conventions
(`~/.claude/CLAUDE.md`: worktrees, commits, PRs, guardrails, identity) apply
unchanged; this file says what they cannot know about this tree.

## One app, two shells

Moment Tally ships as **one universal App Store record**: the macOS
menu-bar app and the iPhone/iPad app share a bundle id, a CloudKit
container and a version counter. Treat the platforms as peers — the project
started Mac-only and avoided Xcode entirely, and the tree still shows that
history, but iOS is not an add-on.

| Layer | Target | Where | Builds with |
| --- | --- | --- | --- |
| Domain + store | `MomentTallyCore` | `Sources/MomentTallyCore` | `swift build`, any host incl. Linux |
| Shared app layer | `MomentTallyKit` | `Sources/MomentTallyKit` | `swift build` on a Mac |
| Mac shell | `MomentTally` | `Sources/MomentTally` | `swift build`; `scripts/bundle-app.sh` makes the .app |
| iOS shell | `MomentTallyIOS` | `Sources/MomentTallyIOS` | the Xcode project below |
| Xcode app target | `MomentTallyIOSApp` | `ios/` (`project.yml` → committed `MomentTally.xcodeproj`) | `just ios-*`, Xcode, Bitrig |
| CLI | `MomentTallyCLI` | `Sources/MomentTallyCLI` | `swift build` |

Each `Sources/*` directory has a README with its membership test — read it
before adding a file. The short version: if both apps render it, the kit;
if only one does, that platform's shell; if it touches process or window
machinery, the shell.

**Entry points.** The Mac app is pure SwiftPM and must stay buildable with
`swift build` alone — do not add a Mac target to the Xcode project; two
build paths for one app drift. The iOS app is entered through
`ios/MomentTally.xcodeproj`, which is generated from `ios/project.yml` and
committed. After editing the spec, run `just ios-project` and commit both.
Version numbers come from git at build time (bundle-app.sh for the Mac,
the project's post-build script for iOS); never hand-edit one.

## Verifying UI work

- `just build` / `swift build` then launch in demo mode for the Mac;
  `just ios-run`, `just ios-matrix-run` and `just ios-test` for iOS. The
  `verify` skill holds the full loop and the AX caveats; the `capture`
  skill produces release assets. Both run on any Mac with the toolchain;
  neither is tied to a host. Both carry **one gate — read it**:
  - *Harness gate.* In a Bitrig session (its app in the parent-process
    chain, or its variables in `env`), Bitrig's build, simulator and
    screenshot facilities are the loop. Do not run the skills' cycles
    beside it. To see the seeded demo data (the quick-start grid with
    cards), set the demo variables in the Bitrig simulator's launchd
    before `bitrig preview` — every app it launches inherits them:

        xcrun simctl --set ~/Library/Bitrig/Simulators spawn <udid> \
          launchctl setenv MOMENTTALLY_DEMO 1   # and MOMENTTALLY_DEMO_ONBOARDED 1

    (`xcrun simctl --set ~/Library/Bitrig/Simulators list devices booted`
    names the udid; the setting lasts until that simulator reboots.) The
    `MomentTallyIOSApp Demo` scheme does not help here: Bitrig lists one
    scheme per app target and never offers it. Bitrig's branch-and-PR flow
    is GitHub-only; see below.
- A UI change is verified when it has been seen on the Mac popover and on
  the iOS device matrix (phone, both tablets, both orientations) — the
  verify skill explains why.

## Git and the forge

- `origin` is the forge (gitea on `forge.streetfortress.cloud`); GitHub is a
  read-only mirror. PRs go to the forge with `tea pr create --login
  sfi-agent`. Never open a PR on the GitHub mirror — Bitrig's GitHub
  import would, so open a local worktree in Bitrig instead and PR by hand.
- Feature work in a worktree under `~/worktrees/moment-tally/<branch>`.
  The capture pipeline writes README assets into the tree it runs from and
  needs its own worktree too.
- Licensed brand fonts never enter this repo (it mirrors publicly); they
  inject at build time from `~/.sfi/brand-assets/fonts` on both platforms.

## CI

The Gitea Actions job runs on Linux: the core suite plus a parse of every
Swift file. Neither app is compiled in CI — a Mac runner is a separate
decision. Until then, a change to the kit or either shell is only known to
build when a Mac has built it, so say which host built what in the PR.

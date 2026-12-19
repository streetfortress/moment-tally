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
| Mac shell | `MomentTally` | `Sources/MomentTally` | `just build`; `scripts/bundle-app.sh` makes the .app |
| iOS shell | `MomentTallyIOS` | `Sources/MomentTallyIOS` | the Xcode project below |
| Xcode app target | `MomentTallyIOSApp` | `ios/` (`project.yml` → committed `MomentTally.xcodeproj`) | `just ios-*`, Xcode, Bitrig |
| CLI | `MomentTallyCLI` | `Sources/MomentTallyCLI` | `swift build` |

Each `Sources/*` directory has a README with its membership test — read it
before adding a file. The short version: if both apps render it, the kit;
if only one does, that platform's shell; if it touches process or window
machinery, the shell.

**Entry points.** The Mac app is pure SwiftPM and must stay buildable with
the Xcode toolchain's `swift build` alone — do not add a Mac target to the Xcode project; two
build paths for one app drift. Build it with `just build`, which is
`scripts/swift-build.sh`: `swift build` plus the linked-SDK stamp the Swift
Build backend drops (#408). A bare `swift build` compiles the same code, but
its binary reads as linked against the macOS 14 SDK, and the popover then
renders in compatibility mode (flat material, a window that does not grow
with a hover expansion) — never judge the popover from one. The iOS app is entered through
`ios/MomentTally.xcodeproj`, which is generated from `ios/project.yml` and
committed. After editing the spec, run `just ios-project` and commit both.
Version numbers come from git at build time (bundle-app.sh for the Mac,
the project's post-build script for iOS); never hand-edit one.

## Strings

Every string a user reads is an entry in a string catalog, and the code
refers to it through a symbol the build generates from the entry's key
(#326). English exists once, as the entry's `en` value; nothing a user
reads is a literal in Swift.

- **Catalogs.** One per target that owns a bundle:
  `Sources/<Target>/Resources/Localizable.xcstrings` for the kit, the two
  shells and the activity module; `ios/App` and `ios/Widgets` each have a
  `Localizable.xcstrings` (the Stop intent, which compiles into both) and
  an `InfoPlist.xcstrings` (the display name). Core and the CLI have none:
  their output is English by policy.
- **Entries are manual, keyed `area.camelSlug`**: `menuContent.quickStart`,
  `tagReview.valueCount`, and `common.cancel` for a string several files of
  one target share. The area is the file stem with the `IOS`/`Mac` prefix
  and the `View`/`Sheet`/`Page`/`Sections` suffix dropped. The build
  generates `LocalizedStringResource.menuContentQuickStart` from the key
  (camel-cased at the dots); a format argument becomes a typed parameter,
  `%lld` an `Int`, `%@` a `String`.
- **Call sites**: `Text(.menuContentQuickStart)`. A control whose
  initializer takes no `LocalizedStringResource` on our deployment targets
  (`Button`, `Label`, `Toggle`, `Section`, `TextField`, `.help`, a chart's
  `.value` label) takes `String(localized: .menuContentQuickStart)`. Data
  — a bare number, a `key: value` pair, a separator, a user's own text —
  is `Text(verbatim:)`, never an entry.
- **Plurals are catalog variants**: `one`/`other` under
  `variations.plural`, the count as the first `%lld`, and the call passes
  the `Int`. Two counts in one sentence are two entries joined with
  `Text(verbatim: " · ")`.
- **To add or change a string**: write the entry in the catalog JSON by
  hand (key, `"extractionState" : "manual"`, the `en` value), then use the
  symbol; the compiler fails on a symbol with no entry. `just strings` runs
  `scripts/check-strings.py`, which CI also runs: no localizable literal in
  the sources, every entry manual with an `en` value and referenced from
  its target. The symbol generation needs the Swift Build backend — the
  Xcode toolchain's `swift build` (SwiftPM's default since Swift 6.4) or
  Xcode — so the Command Line Tools alone no longer build the app layers.
- **The App Intents exception.** An intent's title, description and
  parameter titles must be string literals, or the metadata processor
  halts the build. So `ios/Shared/StopTimerIntent.swift` keeps its three
  English literals, and `ios/App` and `ios/Widgets` hold them keyed by
  their own text, with no symbol; the check knows the file. Nothing else
  gets this exception.
- **Languages are added in the catalogs only, and a language is declared
  only when complete**: an untranslated key renders as its identifier, not
  as English. bundle-app.sh writes `CFBundleLocalizations` from English
  plus every `.lproj` the build emits; the iOS app declares its languages
  through its own catalogs. There is no in-app picker: iOS and macOS offer
  a per-app language in Settings once the app declares two.

## Verifying UI work

iOS work happens in Bitrig (since 2026-12), and Bitrig is the loop for it:
`bitrig preview` builds and launches in its simulator, and its simulator
tools tap, screenshot and record. The Mac app stays `swift build` and a
demo-mode launch.

- **In a Bitrig session** (its app in the parent-process chain, or its
  variables in `env`), do not run `just ios-run` or the `verify` skill's
  cycles beside it. To see the seeded demo data (the quick-start grid with
  cards), run `just bitrig-demo` after the simulator boots and before
  `bitrig preview`. It sets the demo variables in the launchd of every
  booted Bitrig simulator, and every app launched after that inherits
  them, until that simulator reboots. A simulator booted later (the iPad
  after the iPhone) needs another run; `just bitrig-demo off` clears. The
  `MomentTallyIOSApp Demo` scheme does not help here: Bitrig lists one
  scheme per app target and never offers it. `bitrig preview` launches
  where the user's preview is; to see another device, `bitrig build` and
  `bitrig run … -destination id=builtin/ipad`.
- **In a plain terminal**, `just build` then launch in
  demo mode for the Mac; `just ios-run` and `just ios-test` for iOS. The
  `verify` skill holds that loop and the AX caveats; the `capture` skill
  produces release assets. Neither is tied to a host.
- **What counts as verified.** An iOS change: seen in the simulator on the
  iPhone. Look at the iPad too when the change depends
  on width (the launcher grid's columns, the split root, anything
  size-class-keyed). A change to what the Mac renders: seen in the Mac
  popover or window. There is no device matrix to clear any more — the
  phone-plus-two-tablets-in-both-orientations gate (#269) predates Bitrig;
  `just ios-matrix*` remain as tools, not as a requirement.
- An animation is verified from a recording, not a screenshot: record the
  simulator, then read the frames (`ffmpeg … fps=20,tile=…`). A still
  shows where a transition ends, not what it does on the way.

## Git and the forge

- `origin` is the forge (gitea on `forge.streetfortress.cloud`); GitHub is a
  read-only mirror. PRs go to the forge with `tea pr create --login
  sfi-agent`. Never open a PR on the GitHub mirror — Bitrig's GitHub
  import would, so open a local worktree in Bitrig instead and PR by hand.
- Feature work in a worktree under `~/worktrees/moment-tally/<branch>`.
  The capture pipeline writes README assets into the tree it runs from and
  needs its own worktree too.
- **Bitrig is the exception.** Bitrig loads a project from one directory,
  and a new worktree per branch means a reload of the project per branch.
  So it stays opened on one standing directory,
  `~/worktrees/moment-tally/bitrig-branch` (the primary checkout is
  `~/oss/moment-tally`), and a session there switches branches in place:
  `git fetch`, then `git switch -c issue-<n> origin/main`. The directory
  name is not a branch name; it can sit on a detached HEAD between tasks.
- Licensed brand fonts never enter this repo (it mirrors publicly); they
  inject at build time from `~/.sfi/brand-assets/fonts` on both platforms.

## CI

The Gitea Actions job runs on Linux: the core suite plus a parse of every
Swift file. Neither app is compiled in CI — a Mac runner is a separate
decision. Until then, a change to the kit or either shell is only known to
build when a Mac has built it, so say in the PR what was built and how
(Bitrig for iOS, `just build` for the Mac).

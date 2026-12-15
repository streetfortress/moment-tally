# ios/ — the Xcode world

Everything Xcode-specific in one directory, deliberately *outside*
`Sources/`:

- `project.yml` — the xcodegen spec, the source of truth.
- `MomentTally.xcodeproj` — generated from the spec and **committed**, so
  Xcode, Bitrig and a GitHub import open the app with no generate step
  and no xcodegen. The build recipes never regenerate it; after editing
  `project.yml`, run `just ios-project` and commit spec and project
  together (`ios-build` warns when the spec is newer than the project).
  Two things keep the output byte-stable: the version pair is stamped into
  the built Info.plist by a post-build script (from `git describe` and the
  commit count, like `bundle-app.sh`) instead of being written into the
  project, and the package is referenced through the symlink below. Only
  `xcuserdata/` stays gitignored.
- `Package` — a symlink to `..`, the repo root, which *is* the SwiftPM
  package. xcodegen names the package reference after the last path
  component, so `path: ..` would bake the checkout directory's name into
  the project and every differently named worktree would regenerate a
  diff. It points up the tree, so a recursive walk that follows symlinks
  loops; `find` and `grep -r` don't follow by default, and nothing in the
  build walks `ios/` but Xcode.
- `MomentTally.entitlements` — the iCloud container claim (#317), the iOS
  twin of `scripts/MomentTally.entitlements`. Referenced from `project.yml`
  through `CODE_SIGN_ENTITLEMENTS`, not xcodegen's `entitlements:` key,
  which would regenerate (and empty) the file on every `just ios-project`.
  Automatic signing mints the profiles that grant it; there is no
  environment key — Xcode leaves simulator and Xcode-run builds unstamped
  (Development) and the App Store export claims Production, and
  `BuildEntitlements` reads whichever the binary carries.
- `App/MomentTallyApp.swift` — the Xcode app target's `@main`: font
  registration, the launch hook and `MomentTallyRootView()`. It's ~20 lines because the iOS
  app itself is the package target
  [Sources/MomentTallyIOS](../Sources/MomentTallyIOS/README.md), the peer
  of the Mac shell `Sources/MomentTally`. This file can only see that
  target's three `public` symbols — the package-access boundary stops at
  the package edge.
- `Widgets/` — the widget extension `MomentTallyWidgets` (#374): its
  `@main` bundle and the `NSExtension` plist. The running timer's Live
  Activity is all it holds today; the views come from the package's
  [MomentTallyActivity](../Sources/MomentTallyActivity/README.md).
- `Shared/StopTimerIntent.swift` — the Live Activity's Stop intent,
  compiled into both the app and the extension, so each bundle carries
  its App Intents metadata.

## Why top-level, not under Sources/?

`Sources/` is SwiftPM territory: each directory there is a target declared
in `Package.swift`, buildable by the Xcode toolchain's `swift build` with
no project — the Mac pipeline's deliberate property. An iOS app bundle can't be
a SwiftPM product (simulator, device deploy, and App Store upload all
require Xcode), so the app shell and project spec sit outside the package
in their own tree, keeping the boundary legible: if it's under `ios/`,
only Xcode ever reads it.

The Xcode app target (and its scheme) is named `MomentTallyIOSApp`. Not
`MomentTally`: that collides with the package's Mac executable product and
makes Xcode's by-name matching drag Sparkle into the iOS link. Not
`MomentTallyIOS` either: that is the package's iOS shell module, and an
app target of the same name shadows it — Xcode then cannot resolve the
`import MomentTallyIOS` in its own source.

A second scheme, `MomentTallyIOSApp Demo`, runs the same target with
`MOMENTTALLY_DEMO=1` and `MOMENTTALLY_DEMO_ONBOARDED=1` in its launch
action: the seeded demo data set, past the onboarding tour. It exists for
Xcode's Run, which reads schemes and takes no flags of its own; `just
ios-run` passes the variables through simctl itself. Bitrig (v0.36) lists
one scheme per app target, so it never offers this one — a Bitrig session
sets the variables in its simulators with `just bitrig-demo` instead (see
the repo `CLAUDE.md`, harness gate).

## Commands

    just ios-project     # regenerate the .xcodeproj after a project.yml edit
    just ios-build       # build for the simulator
    just ios-run         # install + launch on a booted simulator
    just ios-test        # core+kit suite on a simulator destination
    just ios-device      # build, install, launch on a plugged-in iPhone

Brand fonts inject at build time from `~/.sfi/brand-assets/fonts` when
present (never committed — this repo mirrors publicly); builds without
them fall back to system faces.

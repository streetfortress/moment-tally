---
name: verify
description: Build, launch, and verify Moment Tally changes — the Mac app AX-driven in demo mode, the iOS app in the simulator. Auto-invoke from a plain terminal session on any Mac with the toolchain; never beside a harness (Bitrig) that owns the build and simulator.
---

# Verifying Moment Tally

> **Harness gate:** this skill describes the *plain-terminal* loop — Claude
> Code in a shell or a herdr pane, where nothing else builds or drives the
> app. When a harness owns the session (Bitrig: its app in the parent-process
> chain, or its variables in `env`), the harness's build, simulator,
> screenshot and tap facilities **are** the loop — use them, and do not start
> `just build` / `just ios-run` cycles beside them. Field note (2026-12, a
> Bitrig session): the agent read this skill and reproduced its
> loop instead of using the harness's simulator; that is the failure this
> gate names. Everything below the gate still applies as reference (demo
> mode flags, the AX caveats) whichever loop runs. iOS work is in Bitrig
> day to day, so for iOS this skill is the fallback, not the default.
>
> There is no machine gate: the loop runs on any Mac with the toolchain.
> Device loads on a plugged-in iPhone stay Steven's call.

## Build & launch

```bash
just build          # scripts/swift-build.sh: swift build + the linked-SDK stamp (#408)
./.build/debug/MomentTally > /tmp/app.log 2>&1 &   # plain bash background; wait ~5-10s
```

Always `just build`, never a bare `swift build`: the bare build's binary
reads as linked against the macOS 14 SDK, and its popover renders in
compatibility mode — flat material, smaller radius, and a window that clips
instead of growing when a row expands (#408). Nothing seen in such a
popover counts as verified. Demo mode (`--demo` or `MOMENTTALLY_DEMO=1`)
never touches the Keychain — token reads and sync connects are guarded by
`!isDemo` — so the unsigned binary launches with zero prompts and is the
preferred target for screenshots and AX driving there. Add
`MOMENTTALLY_DEMO_ONBOARDED=1` to start past the onboarding tour (demo mode
only; the real flag is never touched) — a verify launch is then:

```bash
MOMENTTALLY_DEMO=1 MOMENTTALLY_DEMO_ONBOARDED=1 ./.build/debug/MomentTally &
SIMCTL_CHILD_MOMENTTALLY_DEMO=1 SIMCTL_CHILD_MOMENTTALLY_DEMO_ONBOARDED=1 just ios-run
```

## Looking at it (token budget)

Screenshots are the cost of a verify session, and a review eye needs a
third of capture density. `source .claude/skills/shared/verify.zsh` (it
sources the capture drivers' lib.zsh too) and use:

- `vshot out.png "Moment Tally"` / `simshot out.png "iPad mini (A17 Pro)"`
  — window-ID and simulator stills downsampled to `VSHOT_MAX` (900px long
  edge; `VSHOT_MAX=0` for full size). Read these, not raw captures.
- `vsheet sheet.png 500 3 a.png b.png …` — one contact sheet from many
  shots (tile.swift): an eight-tab audit is one image read, not eight.
- `devhub_tap "<sim>" x y [image.png]` / `devhub_swipe "<sim>" x1 y1 x2 y2
  [image.png]` — touch the simulator at the pixel coordinates of a
  screenshot you just read (default space: device pixels). The device
  screen's frame is read live from Device Hub's accessibility tree
  (`iOSContentGroup`), so a toggled sidebar/inspector re-maps itself; the
  helper raises the window and focuses it with a title click first.
- `pr_shots <pr> [-m "lead"] a.png b.png …` — attach the shots you read to
  the PR as one comment (Gitea issue assets via the tea login's token;
  `tea` itself can't attach). A verify pass on a PR branch ends with this:
  the reviewer sees what you saw. File names become captions
  (`mac-week-1000x950.png` → "mac week 1000x950"), so name them for the
  reader, and prefer a `vsheet` per surface to a comment per shot.

**Keychain gotcha (first fixed 2026-07-23):** if launches prompt for the
login-keychain password after every rebuild, the "TraggoMenuApp Dev" cert has
no codeSign trust entry (`security find-identity -v -p codesigning` shows 0
valid), so the ACL's cert-anchored requirement can never validate. Fix once
per machine:

```bash
security find-certificate -c "TraggoMenuApp Dev" -p > /tmp/dev-cert.pem
security add-trusted-cert -r trustRoot -p codeSign \
  -k ~/Library/Keychains/login.keychain-db /tmp/dev-cert.pem   # user confirms a dialog
```

(Setting "Always Trust" in Keychain Access can silently fail to persist —
verify with `security dump-trust-settings`.) A launch stuck in
`SecItemCopyMatching` (state `SN`, ~0 CPU, never appears in System Events)
means a dialog is waiting; only the user can dismiss it.

## Driving it

The element map, screenshot/recording techniques, and every AX caveat (the
text-entry unreliability, the two-instances trap, the popover toggle state)
live in [shared/ax-driving.md](../shared/ax-driving.md) — read it before any
System Events work. The same reference backs the `capture` skill (release
asset batches); add new AX learnings there, not here.

## Verification-specific caveats

- There is no server any more (the sync server went in #272, the Traggo
  import in #275): the local store is the only backend, and iCloud is the
  only transport. A non-demo launch runs against the real local database —
  create your own test timespan (quick-start a tag set, stop it) and delete
  it when done.

## iOS (simulator)

Simulator builds are unsigned — any machine with the iOS runtime works. Demo
mode is the default verification target here too
(`SIMCTL_CHILD_MOMENTTALLY_DEMO=1` keeps the sim build off the Keychain and
the sync path). Xcode's Run gets the same from the `MomentTallyIOSApp Demo`
scheme, whose launch action carries the demo variables; Bitrig never offers
that scheme, so a Bitrig session sets the variables in its simulators with
`just bitrig-demo` instead (the repo `CLAUDE.md`, harness gate). Needs full
Xcode (27+):
the Command Line Tools alone can't build the package any more (no SwiftUI
macro plugin for `@Entry`), so `xcode-select -p` must point at Xcode.app.

```bash
SIMCTL_CHILD_MOMENTTALLY_DEMO=1 just ios-matrix-run   # the matrix: tile + build + launch everywhere
SIMCTL_CHILD_MOMENTTALLY_DEMO=1 just ios-run          # one device (boots "iPhone 17 Pro" if needed)
just ios-test                                         # CoreTests, sim destination
xcrun simctl io "iPhone 17 Pro" screenshot /tmp/shot.png   # evidence, per device
xcrun simctl ui "iPhone 17 Pro" appearance dark            # theme flips (light|dark)
```

- **The device matrix is a tool, not a gate.** It was the gate (#269)
  before iOS work moved into Bitrig; the repo `CLAUDE.md` now says what
  counts as verified: the iPhone always, the iPad when the change depends
  on width. The tool is still here for a side-by-side look: `just
  ios-matrix` boots an iPhone 17 Pro, an iPad mini and an iPad Pro 11-inch
  (`MT_MATRIX="A|B|C"` swaps devices in) and tiles one Device Hub window
  per device across the display, PolyPane-style. `ios-matrix-run` adds one
  build and an install + launch on every booted simulator. Re-running
  re-tiles. The root branches on `horizontalSizeClass` (IOSRootView) —
  compact gets the TabView, regular gets IPadSplitRoot — which is why a
  width-dependent change needs the iPad as well as the phone.
- **Portrait iPad is its own arrangement (#280):** the split root keys
  its axis on geometry (width < height), not size class — landscape is the
  launcher column beside the pane, portrait is the launcher grid over the
  pane in one screen-long scroll. A change to the split root or to the
  launcher's columns needs both orientations.
  Device Hub has no Rotate menu item: the rotate control is the last
  button in the device window's bottom toolbar (`cliclick` it — window
  origin + ~366,1023 at the matrix tiling), and `simctl` can't rotate.
  Touch through `devhub_tap` / `devhub_swipe` (above) rather than by-hand
  `cliclick` mapping. A stray click on the window's toolbar toggles the
  sidebar or the Inspector, which shrinks the device view and (via the
  Inspector's Appearance row) can flip the simulator dark: View › Hide
  Sidebar / Inspectors › Hide Inspector and View › Zoom to Fit restore the
  view, `simctl ui <dev> appearance light` the theme.
- **Device Hub, not Simulator.app:** Xcode 27 replaced Simulator.app with
  `Xcode.app/Contents/Applications/DeviceHub.app` — a tabbed window that
  shows one device at a time (a sidebar click switches the tab), hence one
  window per device. It has no scripting dictionary; scripts/ios-matrix.sh
  drives its menus and sidebar through System Events (needs the terminal's
  Accessibility grant). Headless `simctl boot` / `io screenshot` work
  without it.
- **Name the device in simctl calls:** with several simulators up,
  `booted` resolves to an arbitrary one (observed: the last booted). The
  recipes take a name; do the same in ad-hoc commands.
- **No AX story on iOS:** System Events doesn't reach into the simulator, so
  verification is visual — screenshot per state, or hands-on in Device Hub.
  For a tap when there is no other way, the Device Hub window *is* a Mac
  window: `cliclick` at the screen point of the device's UI element works
  (map simulator points onto the window's device frame from a screenshot).
- **Physical devices** (`just ios-device`, or Bitrig's Run on…) need the
  signing team and an Xcode Apple ID session on the Mac in use. The recipe
  takes the first plugged-in device — one cable at a time is fine. Device
  loads are an explicit-ask step, never part of unprompted verification.

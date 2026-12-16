# MomentTallyIOS — the iOS app shell

The iOS twin of [Sources/MomentTally](../MomentTally/README.md): what the
iPhone and iPad app is, once the domain
([MomentTallyCore](../MomentTallyCore/README.md)) and the shared app layer
([MomentTallyKit](../MomentTallyKit/README.md)) are factored out.
**Membership test: "does only the iOS app render it?"** — the same
question the Mac shell asks of windows and the menu bar, asked of touch
surfaces and size classes.

What lives here:

- `IOSRootView.swift` — `MomentTallyRootView`, the root: compact width
  gets the TabView (#124), regular width gets the split layout (#126).
  Renders the process's one `AppModel`.
- `IOSAppSession.swift` — that `AppModel`, held for the life of the
  process outside any scene (#374): the Live Activity's Stop button can
  launch the app in the background with no scene. `IOSAppLaunch` is the
  `@main`'s hook to start what must run before any scene.
- `LiveActivityController.swift` — keeps the running timers' one Live
  Activity (#374) in step with `activeTimers`, builds its rows (tally
  icon and name, mark chips in their synced colors), and installs the
  Stop seam. The activity's views and data live in
  [MomentTallyActivity](../MomentTallyActivity/README.md).
- `IPadRootView.swift` — the regular-width arrangement: launcher column
  beside the pane in landscape, launcher grid over the pane in portrait
  (#280).
- `IOSLauncherHome.swift` — the touch launcher: running timers, the
  blank-timer row, the quick-start card grid with the ＋ card last (#255,
  #385). A card's quick marks open on a glass panel floated over the grid
  (#299); the grid does not move. The grid, the panel and its lift are
  the kit's (`LauncherQuickMarkPanel.swift`), shared with the Mac launcher
  since #376; this file owns which card is open, arrange mode, the
  floating blank-timer button and the editor sheet — what only touch
  needs.
- `IOSSpanEditor.swift` — the launcher's editor for a running span, as a
  sheet: marks and note.
- `IOSMomentEditorSheet.swift` — the full moment editor
  (`TimeSpanEditorView`, a form on iOS) as a sheet over any tab. The
  root injects it as the `editSpan` action: Log rows, Calendar blocks and
  Marks moments open it; the Log does not expand rows in place on iOS.
- `IOSMarksView.swift`, `IOSMarkKeyView.swift`, `IOSMarkValueView.swift`,
  `IOSMarkMoveSheet.swift`, `IOSStagedChangesSheet.swift` — the touch
  mark review: keys, then a key's values, then a value's moments, one
  screen each, under History. Swipe and select stand in for the Mac's
  drag and shift-click; every edit stages on the shared `TagReviewModel`.
- `IOSOnboardingView.swift`, `IOSWalkthroughPages.swift`,
  `IOSStarterTalliesPage.swift` — the first-run sequence (#93 on iOS):
  Welcome with the iCloud card, then the Mac's seven-page walkthrough as
  a full-screen pager. The story (demo week, smells, personas, the
  tally write) is the kit's `WalkthroughModel`; these files only lay it
  out for touch. The root presents it once per install, and Help replays
  it over its own sheet.
- `BrandFonts.swift` — the `public` face of the brand typography for the
  Xcode shell, which cannot see `Brand` (`package` access).
- `Resources/Localizable.xcstrings` — the shell's string catalog (#326):
  every string rendered here is an entry, used through the symbol the
  build generates from its key. The repo `CLAUDE.md` ("Strings") has the
  rule and the key convention.

Every file is whole-file `#if os(iOS)`. A Mac `swift build` compiles the
target to an empty module, which is what lets one `Package.swift` declare
both shells and keeps the Mac app a plain `swift build`.

## Why a package target, not files in the Xcode app

The Xcode app target (`ios/App/`) sits outside the SwiftPM package and
cannot see `package`-access symbols — SwiftPM derives `-package-name` from
the checkout directory, so worktrees would each mint a different name and
`SWIFT_PACKAGE_NAME` can't join the boundary portably. Before this target
existed the iOS surfaces lived inside the kit, prefixed `IOS`, so they
could reach the kit's API; the kit then had to export a `public` façade
for the shell. Moving them into their own target inside the package gives
them the kit's `package` API for free, makes the iOS app a directory you
can point at, and shrinks the public surface to the three symbols the
twenty-line `@main` needs: `MomentTallyRootView`, `BrandFonts` and
`IOSAppLaunch`.

Rules of the module:

- **SwiftUI, and UIKit only behind the smallest fork that works.** UIKit
  machinery the whole app observes belongs in the kit behind `#if
  os(iOS)`, like the Mac's AppKit forks.
- **`package` access** throughout, except the three `public` symbols above.
- **No resources.** Brand art, fonts and license texts ride in the kit's
  resource bundle; `Brand.resources` finds it from the iOS app too.
- Navigation stays abstract: surfaces route through the `openAppSection`
  environment action (the kit's `Navigation.swift`); this target decides
  what a section means on iOS (a tab, or a sheet over it).

## Building

The Xcode project in [ios/](../../ios/README.md) is the only way to build
this target for a device or simulator; see that README and the `ios-*`
recipes in the justfile.

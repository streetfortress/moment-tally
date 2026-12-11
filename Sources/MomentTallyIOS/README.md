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
  Owns the `AppModel`, exactly like the Mac's `MomentTallyApp`.
- `IPadRootView.swift` — the regular-width arrangement: launcher column
  beside the pane in landscape, launcher grid over the pane in portrait
  (#280).
- `IOSLauncherHome.swift` — the touch launcher: running timers, the
  blank-timer row, the quick-start card grid (#255).
- `IOSSpanEditor.swift` — the launcher's editor for a running span, as a
  sheet: marks and note.
- `IOSMomentEditorSheet.swift` — the full moment editor (the Log row's
  `TimeSpanEditorView`) as a sheet over any tab. The root injects it as
  the `editSpan` action: Calendar blocks and Marks moments open it
  instead of a hop to the Log.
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

Every file is whole-file `#if os(iOS)`. A Mac `swift build` compiles the
target to an empty module, which is what lets one `Package.swift` declare
both shells and keeps the Command Line Tools pipeline for the Mac app
intact.

## Why a package target, not files in the Xcode app

The Xcode app target (`ios/App/`) sits outside the SwiftPM package and
cannot see `package`-access symbols — SwiftPM derives `-package-name` from
the checkout directory, so worktrees would each mint a different name and
`SWIFT_PACKAGE_NAME` can't join the boundary portably. Before this target
existed the iOS surfaces lived inside the kit, prefixed `IOS`, so they
could reach the kit's API; the kit then had to export a `public` façade
for the shell. Moving them into their own target inside the package gives
them the kit's `package` API for free, makes the iOS app a directory you
can point at, and shrinks the public surface to the two symbols the
twenty-line `@main` needs: `MomentTallyRootView` and `BrandFonts`.

Rules of the module:

- **SwiftUI, and UIKit only behind the smallest fork that works.** UIKit
  machinery the whole app observes belongs in the kit behind `#if
  os(iOS)`, like the Mac's AppKit forks.
- **`package` access** throughout, except the two `public` symbols above.
- **No resources.** Brand art, fonts and license texts ride in the kit's
  resource bundle; `Brand.resources` finds it from the iOS app too.
- Navigation stays abstract: surfaces route through the `openAppSection`
  environment action (the kit's `Navigation.swift`); this target decides
  what a section means on iOS (a tab, or a sheet over it).

## Building

The Xcode project in [ios/](../../ios/README.md) is the only way to build
this target for a device or simulator; see that README and the `ios-*`
recipes in the justfile.

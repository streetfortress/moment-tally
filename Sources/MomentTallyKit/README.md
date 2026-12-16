# MomentTallyKit — the shared app layer

The app, minus the shell. **Membership test: "is this something *any*
Moment Tally app renders or observes?"** Two shells (the Mac menu-bar app
and the iOS app) build against this one module, which is what makes
cross-platform parity structural rather than copy-maintained (#123/#124,
completed by #125).

The name follows Apple's own convention: `-Kit` frameworks (AppKit,
UIKit, WidgetKit) are what you build an app against; `Core-` frameworks
are the engine underneath. Same relationship here — the kit sits on
[MomentTallyCore](../MomentTallyCore/README.md) exactly like UIKit sits
on CoreGraphics.

What lives here:

- `AppModel` and its sub-models (`HistoryModel`, `TagReviewModel`,
  `SpanEditSession`) — the observable state both apps drive.
- `Brand` — colors, gradients, typography, `TallyMarkIcon` and
  `TagSetIcon`. The favicon geometry under them, `TallyMarkShape`, lives
  in [MomentTallyActivity](../MomentTallyActivity/README.md): the Live
  Activity draws it too.
- The portable components and views (`Views/`): the launcher grid
  (`LauncherRowLayout`), its cards and the quick-mark panel both
  launchers float over them on glass (`LauncherQuickMarkPanel.swift`,
  `QuickMarkGlass.swift`), the Mac's launcher pane (`LauncherView`),
  menu/chip primitives, reorder grips, the anchored color picker, and the
  window/tab-hosted sections both apps show (Log, Calendar, Charts,
  Settings, Help, Review).
- The service layer both apps share: `Keychain`, `BuildEntitlements`,
  `LogFilter`.
- `Bundle+Kit.swift` — the kit's resource bundle, for the brand art.
  `Resources/Localizable.xcstrings` — every string the kit renders (#326),
  used through the symbol the build generates from each key
  (`Text(.settingsMenu)`, `String(localized: .commonCancel)`). The repo
  `CLAUDE.md` ("Strings") has the rule and the key convention.

What does *not* live here: the shells. The Mac menu-bar app is
[Sources/MomentTally](../MomentTally/README.md); the iPhone/iPad app is
[Sources/MomentTallyIOS](../MomentTallyIOS/README.md). Each is a peer
target over this module, and the iOS surfaces moved out to theirs so the
kit holds only what both render.

Rules of the module:

- **SwiftUI yes; AppKit/UIKit only behind `#if os(...)`,** and only for
  small forks (color decomposition, dynamic colors). Anything that
  *fronts* single-platform machinery — NSWindow managers, NSColorPanel,
  Sparkle, SMAppService — belongs to the shell instead (see
  [Sources/MomentTally](../MomentTally/README.md) and its `*Mac.swift`
  splits).
- **`package` access** throughout, no `public` symbols. Both shells are
  targets inside the package and see the `package` API directly; the
  Xcode app target in `ios/`, which sits outside the boundary, reaches the
  app through the iOS shell target's three `public` symbols, not through
  this module (see that README for why the boundary can't be joined).
- Navigation stays abstract: portable views route through the
  `openAppSection` environment action (`Navigation.swift`); each shell
  decides what that means (settings-window tab on the Mac, TabView
  tab/sheet on iOS).

Ties break on **who consumes it, not what it imports** — `TrailingRange`
is pure Foundation and could compile in core, but only UI reads it, so
it's here.

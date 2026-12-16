# MomentTally — the Mac app shell

The macOS executable target: what's left when the domain
([MomentTallyCore](../MomentTallyCore/README.md)) and the shared app layer
([MomentTallyKit](../MomentTallyKit/README.md)) are factored out.
**Membership test: "does it touch process, window, or a single-platform
framework?"**

What lives here:

- `App.swift` — `@main`, the `MenuBarExtra` scene, the main-menu commands
  (File › Close, Settings…, Help) and the app delegate that applies the
  activation policy at launch and answers a Dock-tile click. The iOS twin
  is `ios/App/MomentTallyApp.swift`; both are thin shells over the kit.
- `MacShell` — the shell-owned observables: `UpdaterModel` (Sparkle),
  `LoginItemModel` (SMAppService) and `DockPresenceModel` (the activation
  policy, #284). Deliberately *not* `AppModel` properties: none has an
  iOS analogue, so they ride the SwiftUI environment beside the model
  instead (#124).
- `DockPresence.swift` — where the app shows itself: a three-state
  Settings choice (Dock while a window is open, the default; Dock and
  menu bar; menu bar only) applied by flipping `NSApp`'s activation policy
  at runtime, with the two window managers reporting their windows.
- Window machinery: `SettingsWindowManager` (the NSTabViewController
  settings window), `OnboardingWindowManager`.
- The Mac halves of split files: `BrandMac.swift` (NSImage brand
  accessors over the kit's bundle), `MenuComponentsMac.swift`
  (`TagColorPicker`, the NSColorPanel sweeper, `KeyViewLoopRefresher`).
- `Resources/Localizable.xcstrings` — the shell's strings (#326): every
  string rendered here is an entry, and the code uses the symbol the build
  generates from its key (`Text(.menuContentQuickStart)`). The repo
  `CLAUDE.md` ("Strings") has the rule and the key convention.
- `Views/` — the window-hosted content views (Log, Calendar, Charts,
  Settings, Help, onboarding/walkthrough). Most are portable SwiftUI that
  **#125 moves into the kit**; they're here for now, not by principle.
  The walkthrough's data (`WalkthroughModel`, `WalkthroughPersona`, the
  tally write) already lives in the kit, shared with the iOS pager; its
  fixed-window layout stays here.

A note on the name: this target is `MomentTally` because it *was* the
whole app before the split — and the name is load-bearing: it's the
product/binary name inside `MomentTally.app` and the stem of the resource
bundle (`MomentTally_MomentTally.bundle`, the shell's string catalog since
#326) that `bundle-app.sh` copies into Contents/Resources. Renaming it to `MomentTallyMac` would be
churn across the release pipeline for symmetry's sake. The iOS twin is
[Sources/MomentTallyIOS](../MomentTallyIOS/README.md), a peer target over
the same kit; its Xcode app target and project live in
[ios/](../../ios/README.md), outside the package, because an iOS app
bundle can't be a SwiftPM product.

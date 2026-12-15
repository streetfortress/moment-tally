# MomentTallyActivity — the running timers as a Live Activity

The iOS twin of the Mac's menu-bar label (#374): the running spans on the
Lock Screen and in the Dynamic Island, a row each with a Stop button.
The design is the Paper mockup on the "Live Activity" page.
**Membership test: "does the widget extension need it?"** — the
extension links this module and nothing else in the package, so it stays
small and free of GRDB, CloudKit and the kit.

What lives here:

- `TimerActivityAttributes.swift` — the activity's data. One activity
  covers every running span, so nothing is fixed; the content state holds
  up to two rows (icon, name, tint, colored chips) and a count of the rest.
- `TimerActivityViews.swift` — the Lock Screen banner (one timer: icon and
  name large, chips below; several: a row per span) and the island's
  compact, minimal and expanded views. Views with a Stop button are
  generic over the intent, because the intent type lives in the Xcode
  targets (below). `ChipFlow` folds the chips that do not fit into "+N".
- `LiveTimerStop.swift` — the seam from the Stop intent to the store. The
  iOS shell installs the handler at launch.
- `TallyMarkShape.swift` — the brand mark's geometry. A tally whose icon is
  the mark draws it on the Lock Screen, so it moved here from the kit, and
  the kit imports it. The one file that builds on the Mac too.
- `Resources/Localizable.xcstrings` — the Lock Screen's few strings
  (#326), used through the symbols the build generates from their keys.
  The Stop intent's own strings are not here: that file compiles into the
  Xcode targets, so they land in `ios/App/Localizable.xcstrings` and
  `ios/Widgets/Localizable.xcstrings`.

What does not:

- **The Stop intent** (`ios/Shared/StopTimerIntent.swift`). The app and
  the extension both compile it from source, so its App Intents metadata
  lands in each bundle directly. An intent in a package library needs an
  `AppIntentsPackage` signpost and a framework bundle for its metadata;
  two source files avoid both.
- **When to start, update and end the activity, and what the rows say.**
  That reads the `AppModel` (tallies, mark colors, the kit's text-color
  rule), so it is the iOS shell's `LiveActivityController`. The widget
  draws only what it is sent.

Every file but the mark's shape is whole-file `#if os(iOS)`, like the iOS
shell. The surface is `public` because the Xcode targets sit outside the
package boundary.

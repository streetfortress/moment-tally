#if os(iOS)
import ActivityKit
import Foundation

/// The running timers as one Live Activity (#374): the iOS twin of the
/// Mac's menu-bar label. One activity covers every running span, as the
/// menu bar shows one clock: a row per span, oldest first, as many as the
/// banner holds, then a count. One activity also keeps the app to one
/// slot of the Dynamic Island, which the system shares among all apps.
///
/// Nothing about it is fixed, so the attributes carry no field. The app
/// requests the activity when the first span starts and ends it when the
/// last one stops. Everything rides in `ContentState`, which stays plain
/// `Codable` and small: the system caps it at 4 KB, so the app sends at
/// most `ContentState.rowLimit` rows of at most `Row.chipLimit` chips.
public struct TimerActivityAttributes: ActivityAttributes {
    public struct ContentState: Codable, Hashable {
        /// The rows the banner shows. The banner has a fixed maximum
        /// height; two rows and the count line fill it.
        public static let rowLimit = 2

        /// The oldest running spans, oldest first.
        public var rows: [Row]
        /// How many spans run beyond `rows`.
        public var moreRunning: Int

        public init(rows: [Row], moreRunning: Int) {
            self.rows = rows
            self.moreRunning = moreRunning
        }
    }

    /// One running span, as the launcher shows it.
    public struct Row: Codable, Hashable, Identifiable {
        /// Chips past this go into a "+N" chip; the banner shows fewer.
        public static let chipLimit = 6

        public var spanID: Int
        /// The span's start. The views count up from it on their own
        /// (`Text(timerInterval:)`), so the app never updates per second.
        public var start: Date
        /// The name of the tally the span reads as. Nil for a blank timer
        /// or a tally without a name: the chips stand in for the title.
        public var title: String?
        /// The tally's icon. Nil without a tally.
        public var icon: Icon?
        /// The tally's card color, else the first mark's color.
        public var tint: Swatch
        /// The marks, in the span's order, at most `chipLimit`.
        public var chips: [Chip]
        /// Marks beyond `chips`.
        public var moreChips: Int

        public var id: Int { spanID }

        public init(spanID: Int, start: Date, title: String?, icon: Icon?,
                    tint: Swatch, chips: [Chip], moreChips: Int) {
            self.spanID = spanID
            self.start = start
            self.title = title
            self.icon = icon
            self.tint = tint
            self.chips = chips
            self.moreChips = moreChips
        }
    }

    /// A tally's icon: an SF Symbol, or the Moment Tally mark.
    public enum Icon: Codable, Hashable {
        case symbol(String)
        case mark
    }

    /// A color and the text color that reads on it. The app decides the
    /// text color with the kit's own rule, so a chip here matches its
    /// twin in the app.
    public struct Swatch: Codable, Hashable {
        /// `#rrggbb`.
        public var hex: String
        /// Dark text and icons on this color, else white.
        public var darkContent: Bool

        public init(hex: String, darkContent: Bool) {
            self.hex = hex
            self.darkContent = darkContent
        }
    }

    /// One mark of a span, colored as the app colors it.
    public struct Chip: Codable, Hashable {
        /// `key: value`, or the key alone for a mark without a value.
        public var text: String
        public var swatch: Swatch

        public init(text: String, swatch: Swatch) {
            self.text = text
            self.swatch = swatch
        }
    }

    public init() {}
}
#endif

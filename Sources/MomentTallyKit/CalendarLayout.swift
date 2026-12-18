import Foundation
import MomentTallyCore

/// Pure layout decisions for the Calendar (#286), kept off the view so they
/// are unit-testable: the visible hour window, the month grid's day cells,
/// and a day's colour distribution for the month blocks.
package enum CalendarLayout {
    /// The working day the grid shows at the least: 07:00–22:00.
    package static let workingHours = 7..<22

    /// Hours the grid renders: the working day widened to cover every span
    /// touching `days`, so nothing is ever hidden — the empty night is what
    /// gets dropped. (A 24-hour switch added only empty hours; #373 took it
    /// out.) Half-open: `7..<22` draws rows for 07:00 through 21:00 and the
    /// 22:00 line.
    package static func visibleHours(days: [DateInterval],
                                     spans: [TimeSpan], now: Date = Date(),
                                     calendar: Calendar = .current) -> Range<Int> {
        var lower = workingHours.lowerBound
        var upper = workingHours.upperBound
        for day in days {
            for span in spans {
                let start = max(span.start, day.start)
                let end = min(span.end ?? now, day.end)
                guard end > start else { continue }
                let startHour = Int(start.timeIntervalSince(day.start) / 3600)
                let endHour = Int((end.timeIntervalSince(day.start) / 3600).rounded(.up))
                lower = min(lower, max(0, startHour))
                upper = max(upper, min(24, endHour))
            }
        }
        return lower..<upper
    }

    /// The day cells of a month grid: whole weeks per the calendar's first
    /// weekday, from the week holding the 1st through the week holding the
    /// last day — leading and trailing days of the neighbouring months fill
    /// the rows. Count is a multiple of 7.
    package static func monthGridDays(month: Date, calendar: Calendar = .current) -> [Date] {
        guard let monthInterval = calendar.dateInterval(of: .month, for: month),
              let first = calendar.dateInterval(of: .weekOfYear, for: monthInterval.start)?.start,
              let lastDay = calendar.date(byAdding: .second, value: -1, to: monthInterval.end),
              let lastWeek = calendar.dateInterval(of: .weekOfYear, for: lastDay)
        else { return [] }
        var days: [Date] = []
        var cursor = first
        while cursor < lastWeek.end {
            days.append(cursor)
            guard let next = calendar.date(byAdding: .day, value: 1, to: cursor) else { break }
            cursor = next
        }
        return days
    }

    /// The number of week rows in `month`'s grid — `monthGridDays(...)`'s
    /// count over 7, without building the days. The month scroll sizes
    /// every section on each layout pass, so this stays a few calendar
    /// calls instead of one per day (#346).
    package static func monthGridRows(month: Date, calendar: Calendar = .current) -> Int {
        guard let monthInterval = calendar.dateInterval(of: .month, for: month),
              let first = calendar.dateInterval(of: .weekOfYear, for: monthInterval.start)?.start,
              let lastDay = calendar.date(byAdding: .second, value: -1, to: monthInterval.end),
              let lastWeek = calendar.dateInterval(of: .weekOfYear, for: lastDay),
              let days = calendar.dateComponents([.day], from: first, to: lastWeek.end).day
        else { return 0 }
        return days / 7
    }

    /// The month scroll's geometry (#365): square day cards and one gap,
    /// the same between columns as between rows, so a card's neighbours
    /// sit as close across as they do down. The gap grows with the card
    /// (`gapRatio` of its side, within `gapRange`): 6pt reads as a seam
    /// between phone-sized cards and as cramped between iPad ones.
    ///
    /// Cards fill the width, but never so tall that a six-row month and
    /// its title overflow the viewport — a month is never taller than the
    /// page. When the height caps the cards, the grid keeps its gap and
    /// centres in the width; the leftover becomes side margin, not wider
    /// columns.
    package struct MonthGrid: Equatable {
        package var side: CGFloat
        package var gap: CGFloat

        /// The month title's own band; the title row adds a gap below it.
        package static let titleBand: CGFloat = 24
        /// The least margin each side of the grid.
        package static let minInset: CGFloat = 8
        package static let gapRatio: CGFloat = 0.12
        package static let gapRange: ClosedRange<CGFloat> = 6...18
        package static let minSide: CGFloat = 40

        package init(side: CGFloat, gap: CGFloat) {
            self.side = side
            self.gap = gap
        }

        /// The largest grid that fits `width` and, as a six-row titled
        /// section, `height` (`.infinity` for no cap), at most `maxSide`.
        package init(width: CGFloat, height: CGFloat = .infinity, maxSide: CGFloat = .infinity) {
            let available = max(0, width - 2 * Self.minInset)
            // A six-row section is the title band, six sides and eight
            // gaps (`sectionHeight`).
            func fit(_ gap: CGFloat) -> CGFloat {
                let byWidth = (available - 6 * gap) / 7
                let byHeight = (height - Self.titleBand - 8 * gap) / 6
                return max(Self.minSide, min(byWidth, byHeight, maxSide))
            }
            // The gap from the side it would give, then the side from that
            // gap; the clamp only shrinks a gap, so that side still fits.
            let estimate = max(Self.minSide, min(available / (7 + 6 * Self.gapRatio),
                                                 (height - Self.titleBand) / (6 + 8 * Self.gapRatio),
                                                 maxSide))
            let gap = min(max((estimate * Self.gapRatio).rounded(), Self.gapRange.lowerBound),
                          Self.gapRange.upperBound)
            self.init(side: fit(gap).rounded(.down), gap: gap)
        }

        /// Seven cards and the six gaps between them.
        package var width: CGFloat { 7 * side + 6 * gap }

        /// The title row: its band and the gap below it.
        package var titleHeight: CGFloat { Self.titleBand + gap }

        /// A titled section of `rows` weeks: a gap above, the title row,
        /// then each row with the gap below it.
        package func sectionHeight(rows: Int) -> CGFloat {
            gap + titleHeight + CGFloat(rows) * (side + gap)
        }
    }

    /// The first days of every month from `first` through `last` (both
    /// month starts, inclusive) — the month scroll's sections (#304).
    package static func months(from first: Date, through last: Date,
                               calendar: Calendar = .current) -> [Date] {
        guard let start = calendar.dateInterval(of: .month, for: first)?.start,
              let end = calendar.dateInterval(of: .month, for: last)?.start,
              start <= end else { return [] }
        var months: [Date] = []
        var cursor = start
        while cursor <= end {
            months.append(cursor)
            guard let next = calendar.date(byAdding: .month, value: 1, to: cursor) else { break }
            cursor = next
        }
        return months
    }

    /// The tally set with the most clipped seconds in `day` — the day card's
    /// icon (#304). A span counts for the set that reads it as its own
    /// (`TagSet.claimant`, the Launcher's running rule); spans no
    /// set claims count for nothing. Nil when no set has any time. Ties go
    /// to the earlier set in `sets` (the Launcher's order).
    package static func topSet(spans: [TimeSpan], day: DateInterval, sets: [TagSet],
                               quicks: (TagSet) -> [TagRow], now: Date = Date()) -> TagSet? {
        guard !sets.isEmpty else { return nil }
        let quickLists = sets.map(quicks)
        var seconds = [TimeInterval](repeating: 0, count: sets.count)
        for span in spans {
            let start = max(span.start, day.start)
            let end = min(span.end ?? now, day.end)
            guard end > start,
                  let index = TagSet.claimant(of: span.labels, among: sets,
                                              quicks: quickLists)
            else { continue }
            seconds[index] += end.timeIntervalSince(start)
        }
        guard let best = seconds.indices.max(by: {
            seconds[$0] != seconds[$1] ? seconds[$0] < seconds[$1] : $0 > $1
        }), seconds[best] > 0 else { return nil }
        return sets[best]
    }

    /// How deep each block sits in an overlap cascade: 0 for a block that
    /// starts with nothing else running, else one deeper than the deepest
    /// block still running at its start, up to `maxDepth`. `intervals`
    /// come in drawing order — by start, the longer first on a tie — so a
    /// later block draws over the one it overlaps, indented by its depth.
    /// Time stays to scale; nothing is squeezed into a side-by-side lane.
    package static func cascadeDepths(_ intervals: [DateInterval], maxDepth: Int = 3) -> [Int] {
        var running: [(end: Date, depth: Int)] = []
        return intervals.map { interval in
            running.removeAll { $0.end <= interval.start }
            let depth = min(maxDepth, (running.map(\.depth).max() ?? -1) + 1)
            running.append((interval.end, depth))
            return depth
        }
    }

    /// A block on the grid as the collision test sees it: its start and end
    /// in hours (any origin, the same for every block) and the least height
    /// it draws at, in points — a block with text is one line tall however
    /// short its span.
    package struct BlockExtent: Equatable {
        package var start: Double
        package var end: Double
        package var minHeight: Double

        package init(start: Double, end: Double, minHeight: Double) {
            self.start = start
            self.end = end
            self.minHeight = minHeight
        }
    }

    /// A run of blocks whose drawn frames collide (#373). `members` index
    /// the input, in its order; `shown` is the part the grid draws, and the
    /// rest fold into a "+n" pill. A run of one or two draws whole.
    package struct BlockCluster: Equatable {
        package var members: [Int]
        package var shown: [Int]
        package var hidden: [Int] { members.filter { !shown.contains($0) } }
    }

    /// Whether `later`, which starts at or after `earlier` ends, starts
    /// under `earlier`'s drawn frame at `hourHeight`: the frame is taller
    /// than the span only by its minimum height, so this is a collision the
    /// scale makes, and a larger scale ends. Blocks whose *times* overlap
    /// are not a collision: the overlap cascade draws them, to scale.
    private static func collides(_ earlier: BlockExtent, _ later: BlockExtent,
                                 hourHeight: Double) -> Bool {
        later.start > earlier.start
            && later.start >= earlier.end
            && (later.start - earlier.start) * hourHeight < earlier.minHeight
    }

    /// The collision runs among `blocks`, which come in drawing order (by
    /// start, the longer first on a tie). Two blocks join one run when one
    /// collides with the other; a run is every block reachable that way.
    /// Most of a dense area's clutter is short spans in sequence: a
    /// 10-minute span at 40pt/h draws more than twice its height and
    /// covers the top of the next.
    ///
    /// A run of three or more shows its longest block, and the second
    /// longest too when the two do not collide; the pill counts the rest.
    /// As the scale grows the frames separate and the run splits.
    package static func collisionClusters(_ blocks: [BlockExtent],
                                          hourHeight: Double) -> [BlockCluster] {
        var parent = Array(blocks.indices)
        func root(_ i: Int) -> Int {
            var i = i
            while parent[i] != i { parent[i] = parent[parent[i]]; i = parent[i] }
            return i
        }
        for i in blocks.indices {
            for j in blocks.indices where j > i {
                // Starts only grow: once `j` starts past `i`'s tallest
                // possible frame, no later block can collide with `i`.
                if (blocks[j].start - blocks[i].start) * hourHeight >= blocks[i].minHeight { break }
                if collides(blocks[i], blocks[j], hourHeight: hourHeight) {
                    parent[root(j)] = root(i)
                }
            }
        }
        var runs: [Int: [Int]] = [:]
        for i in blocks.indices { runs[root(i), default: []].append(i) }
        return runs.values
            .sorted { $0[0] < $1[0] }
            .map { members in
                guard members.count >= 3 else { return BlockCluster(members: members, shown: members) }
                let byLength = members.sorted {
                    let a = blocks[$0].end - blocks[$0].start, b = blocks[$1].end - blocks[$1].start
                    return a != b ? a > b : $0 < $1
                }
                var shown = [byLength[0]]
                let (first, second) = (min(byLength[0], byLength[1]), max(byLength[0], byLength[1]))
                if !collides(blocks[first], blocks[second], hourHeight: hourHeight) {
                    shown.append(byLength[1])
                }
                return BlockCluster(members: members, shown: shown.sorted())
            }
    }

    /// The least scale at which no two of `members` collide any more —
    /// where the run splits into single blocks. Zero when none collide at
    /// any scale.
    package static func splitHourHeight(_ blocks: [BlockExtent], members: [Int]) -> Double {
        var split = 0.0
        for (n, i) in members.enumerated() {
            for j in members[(n + 1)...] {
                let (a, b) = blocks[i].start <= blocks[j].start ? (blocks[i], blocks[j]) : (blocks[j], blocks[i])
                guard b.start > a.start, b.start >= a.end else { continue }
                split = max(split, a.minHeight / (b.start - a.start))
            }
        }
        return split
    }

    /// A span's or a day's length as the Calendar spells it: "30min",
    /// "1hr", "1hr 45min". Under a minute is "<1min", so a span just
    /// started still reads as a span.
    package static func durationLabel(_ seconds: TimeInterval) -> String {
        let minutes = Int((seconds / 60).rounded(.down))
        guard minutes > 0 else { return "<1min" }
        let hours = minutes / 60, rest = minutes % 60
        switch (hours, rest) {
        case (0, _): return "\(rest)min"
        case (_, 0): return "\(hours)hr"
        default: return "\(hours)hr \(rest)min"
        }
    }

    /// One slice of a day's colour distribution: the first label of the
    /// spans behind it (the block colour's rule) and their clipped seconds.
    package struct DayGroup: Equatable {
        package let label: SpanLabel?
        package let seconds: TimeInterval
    }

    /// Seconds per first-label group within one day, largest first — the
    /// month block's pie. Spans without labels group under nil.
    package static func dayGroups(spans: [TimeSpan], day: DateInterval,
                                  now: Date = Date()) -> [DayGroup] {
        var sums: [SpanLabel?: TimeInterval] = [:]
        for span in spans {
            let start = max(span.start, day.start)
            let end = min(span.end ?? now, day.end)
            guard end > start else { continue }
            sums[span.labels.first, default: 0] += end.timeIntervalSince(start)
        }
        return sums.map { DayGroup(label: $0.key, seconds: $0.value) }
            .sorted {
                $0.seconds != $1.seconds ? $0.seconds > $1.seconds
                    : ($0.label?.key ?? "") + ($0.label?.value ?? "") < ($1.label?.key ?? "") + ($1.label?.value ?? "")
            }
    }
}

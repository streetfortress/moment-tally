// Apple-only (#85): these tests exercise the app layer in MomentTallyKit,
// which (like the SwiftUI beneath it) does not exist on Linux.
#if canImport(MomentTallyKit)
import Foundation
import Testing
@testable import MomentTallyKit
@testable import MomentTallyCore

/// The Calendar's pure layout decisions (#286).
@Suite struct CalendarLayoutTests {
    private var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        c.firstWeekday = 1   // Sunday
        return c
    }

    private func date(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 0, _ min: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min))!
    }

    private func span(_ id: Int, _ start: Date, _ end: Date?) -> TimeSpan {
        TimeSpan(id: id, start: start, end: end, note: "", labels: [SpanLabel(key: "type", value: "x")])
    }

    private var day: DateInterval { DateInterval(start: date(2026, 9, 22), end: date(2026, 9, 23)) }

    // MARK: Visible hours

    @Test func workingDayByDefault() {
        #expect(CalendarLayout.visibleHours(days: [day], spans: [], calendar: calendar)
                == 7..<22)
    }

    @Test func spansOutsideWidenTheWindow() {
        // 05:30–06:10 pulls the start to 05:00; 23:20–23:50 pushes the end to 24.
        let spans = [span(1, date(2026, 9, 22, 5, 30), date(2026, 9, 22, 6, 10)),
                     span(2, date(2026, 9, 22, 23, 20), date(2026, 9, 22, 23, 50))]
        #expect(CalendarLayout.visibleHours(days: [day], spans: spans, calendar: calendar)
                == 5..<24)
    }

    @Test func spansInsideDoNotNarrowIt() {
        let spans = [span(1, date(2026, 9, 22, 10), date(2026, 9, 22, 11))]
        #expect(CalendarLayout.visibleHours(days: [day], spans: spans, calendar: calendar)
                == 7..<22)
    }

    @Test func runningSpanClipsAtNow() {
        let now = date(2026, 9, 22, 22, 30)
        let spans = [span(1, date(2026, 9, 22, 21), nil)]
        #expect(CalendarLayout.visibleHours(days: [day], spans: spans, now: now, calendar: calendar)
                == 7..<23)
    }

    // MARK: Month grid

    @Test func monthGridIsWholeWeeksFromTheFirstsWeek() {
        // September 2026 starts on a Tuesday and ends on a Wednesday: the
        // grid runs Sun Aug 30 … Sat Oct 3, five rows.
        let days = CalendarLayout.monthGridDays(month: date(2026, 9, 1), calendar: calendar)
        #expect(days.count == 35)
        #expect(days.first == date(2026, 8, 30))
        #expect(days.last == date(2026, 10, 3))
    }

    @Test func monthStartingOnTheFirstWeekdayHasNoLeadingDays() {
        // November 2026 starts on a Sunday.
        let days = CalendarLayout.monthGridDays(month: date(2026, 11, 1), calendar: calendar)
        #expect(days.first == date(2026, 11, 1))
        #expect(days.count == 35)
    }

    @Test func monthGridRowsMatchTheGridDays() {
        // Every month of two years, against the grid it sizes (#346):
        // four rows (Feb 2026 starts on a Sunday), five, and six.
        var rows: Set<Int> = []
        for offset in 0..<24 {
            let month = calendar.date(byAdding: .month, value: offset, to: date(2026, 1, 1))!
            let expected = CalendarLayout.monthGridDays(month: month, calendar: calendar).count / 7
            #expect(CalendarLayout.monthGridRows(month: month, calendar: calendar) == expected)
            rows.insert(expected)
        }
        #expect(rows == [4, 5, 6])
    }

    // MARK: Month grid geometry (#365)

    @Test func monthGridOnAWideViewportCentresAtTheHeightsSize() {
        // A landscape iPad's calendar: the height caps the cards, so the
        // grid keeps one gap down and across and leaves side margin.
        let grid = CalendarLayout.MonthGrid(width: 1376, height: 875)
        #expect(grid.gap > 6)
        #expect(grid.sectionHeight(rows: 6) <= 875)
        #expect(grid.width < 1376 - 2 * CalendarLayout.MonthGrid.minInset)
    }

    @Test func monthGridOnANarrowViewportFillsTheWidth() {
        // A phone: the width sets the cards, the gap stays at its least,
        // and the grid spans the width less the insets, to the point.
        let grid = CalendarLayout.MonthGrid(width: 393, height: 700)
        #expect(grid.gap == CalendarLayout.MonthGrid.gapRange.lowerBound)
        let available = 393 - 2 * CalendarLayout.MonthGrid.minInset
        #expect(grid.width <= available && grid.width > available - 7)
    }

    @Test func monthGridHonoursTheSideCapAndTheGapRange() {
        let capped = CalendarLayout.MonthGrid(width: 1000, maxSide: 96)
        #expect(capped.side == 96)
        let huge = CalendarLayout.MonthGrid(width: 4000, height: 4000)
        #expect(huge.gap == CalendarLayout.MonthGrid.gapRange.upperBound)
        #expect(huge.sectionHeight(rows: 6) <= 4000)
        let tiny = CalendarLayout.MonthGrid(width: 100, height: 100)
        #expect(tiny.side == CalendarLayout.MonthGrid.minSide)
    }

    @Test func monthGridSectionHeightCountsTitleRowsAndGaps() {
        let grid = CalendarLayout.MonthGrid(side: 100, gap: 10)
        // A gap above, the 24pt title band and its gap, five rows each
        // with the gap below.
        let expected: CGFloat = 10 + 24 + 10 + 5 * 110
        #expect(grid.sectionHeight(rows: 5) == expected)
        #expect(grid.width == CGFloat(760))
    }

    // MARK: Day groups

    @Test func dayGroupsSumByFirstLabelLargestFirst() {
        let a = TimeSpan(id: 1, start: date(2026, 9, 22, 9), end: date(2026, 9, 22, 10), note: "",
                         labels: [SpanLabel(key: "type", value: "a"), SpanLabel(key: "proj", value: "p")])
        let b = TimeSpan(id: 2, start: date(2026, 9, 22, 10), end: date(2026, 9, 22, 13), note: "",
                         labels: [SpanLabel(key: "type", value: "b")])
        let a2 = TimeSpan(id: 3, start: date(2026, 9, 22, 14), end: date(2026, 9, 22, 15, 30), note: "",
                          labels: [SpanLabel(key: "type", value: "a")])
        let groups = CalendarLayout.dayGroups(spans: [a, b, a2], day: day)
        let labels: [SpanLabel?] = groups.map(\.label)
        let expectedLabels: [SpanLabel?] = [SpanLabel(key: "type", value: "b"),
                                            SpanLabel(key: "type", value: "a")]
        #expect(labels == expectedLabels)
        let seconds: [TimeInterval] = groups.map(\.seconds)
        #expect(seconds == [10_800, 9_000])
    }

    @Test func dayGroupsClipToTheDayAndGroupUnlabelled() {
        // Crosses midnight into the day: only the 00:00–01:00 part counts.
        let overnight = TimeSpan(id: 1, start: date(2026, 9, 21, 23), end: date(2026, 9, 22, 1), note: "", labels: [])
        let groups = CalendarLayout.dayGroups(spans: [overnight], day: day)
        #expect(groups == [CalendarLayout.DayGroup(label: nil, seconds: 3600)])
    }

    // MARK: Month scroll (#304)

    @Test func monthsRunFromFirstThroughLastInclusive() {
        let months = CalendarLayout.months(from: date(2026, 7, 15), through: date(2026, 9, 3), calendar: calendar)
        #expect(months == [date(2026, 7, 1), date(2026, 8, 1), date(2026, 9, 1)])
        #expect(CalendarLayout.months(from: date(2026, 9, 1), through: date(2026, 8, 1), calendar: calendar).isEmpty)
    }

    @Test func topSetIsTheSetWithTheMostClippedTime() {
        let work = TagSet(name: "Work", tags: [TagRow(key: "type", value: "work")])
        let rest = TagSet(name: "Rest", tags: [TagRow(key: "type", value: "rest")])
        let quick = TagRow(key: "focus", value: "deep")
        let quicks: (TagSet) -> [TagRow] = { $0.id == work.id ? [quick] : [] }
        // Work 09–10 plain plus 10–11 honed by its quick label (2h, still
        // Work); Rest 14–16:30 (2h 30m); a span no set claims; a span that
        // crosses out of the day counts only its 23:00–24:00 hour.
        let spans = [
            TimeSpan(id: 1, start: date(2026, 9, 22, 9), end: date(2026, 9, 22, 10), note: "",
                     labels: [SpanLabel(key: "type", value: "work")]),
            TimeSpan(id: 2, start: date(2026, 9, 22, 10), end: date(2026, 9, 22, 11), note: "",
                     labels: [SpanLabel(key: "type", value: "work"), SpanLabel(key: "focus", value: "deep")]),
            TimeSpan(id: 3, start: date(2026, 9, 22, 14), end: date(2026, 9, 22, 16, 30), note: "",
                     labels: [SpanLabel(key: "type", value: "rest")]),
            TimeSpan(id: 4, start: date(2026, 9, 22, 17), end: date(2026, 9, 22, 22), note: "",
                     labels: [SpanLabel(key: "type", value: "other")]),
            TimeSpan(id: 5, start: date(2026, 9, 22, 23), end: date(2026, 9, 23, 5), note: "",
                     labels: [SpanLabel(key: "type", value: "work")]),
        ]
        let top = CalendarLayout.topSet(spans: spans, day: day, sets: [work, rest], quicks: quicks)
        #expect(top?.id == work.id)   // 3h vs 2h 30m
        #expect(CalendarLayout.topSet(spans: [spans[3]], day: day, sets: [work, rest], quicks: quicks) == nil)
        #expect(CalendarLayout.topSet(spans: spans, day: day, sets: [], quicks: quicks) == nil)
    }

    @Test func topSetTiesGoToTheEarlierSet() {
        let a = TagSet(name: "A", tags: [TagRow(key: "k", value: "a")])
        let b = TagSet(name: "B", tags: [TagRow(key: "k", value: "b")])
        let spans = [
            TimeSpan(id: 1, start: date(2026, 9, 22, 9), end: date(2026, 9, 22, 10), note: "",
                     labels: [SpanLabel(key: "k", value: "b")]),
            TimeSpan(id: 2, start: date(2026, 9, 22, 11), end: date(2026, 9, 22, 12), note: "",
                     labels: [SpanLabel(key: "k", value: "a")]),
        ]
        #expect(CalendarLayout.topSet(spans: spans, day: day, sets: [a, b], quicks: { _ in [] })?.id == a.id)
        #expect(CalendarLayout.topSet(spans: spans, day: day, sets: [b, a], quicks: { _ in [] })?.id == b.id)
    }

    // MARK: Setup persistence

    @Test func calendarSetupDecodesWithoutTheNewerKeys() throws {
        // A setup stored before #373 carries the retired 24h switch.
        let stored = Data(#"{"mode":"day","hourHeight":55,"fullDay":true}"#.utf8)
        let setup = try JSONDecoder().decode(CalendarSetup.self, from: stored)
        #expect(setup == CalendarSetup(mode: .day, hourHeight: 55, showDayIcons: true))
        let roundTrip = try JSONDecoder().decode(
            CalendarSetup.self,
            from: JSONEncoder().encode(CalendarSetup(showDayIcons: false)))
        #expect(roundTrip.showDayIcons == false)
    }

    @Test func durationLabelSpellsHoursAndMinutes() {
        #expect(CalendarLayout.durationLabel(30) == "<1min")
        #expect(CalendarLayout.durationLabel(30 * 60) == "30min")
        #expect(CalendarLayout.durationLabel(3600) == "1hr")
        #expect(CalendarLayout.durationLabel(105 * 60) == "1hr 45min")
        #expect(CalendarLayout.durationLabel(105 * 60 + 59) == "1hr 45min")
        #expect(CalendarLayout.durationLabel(8 * 3600 + 45 * 60) == "8hr 45min")
    }

    @Test func cascadeDepthsIndentOnlyWhatOverlaps() {
        let base = Date(timeIntervalSinceReferenceDate: 0)
        func span(_ from: Double, _ to: Double) -> DateInterval {
            DateInterval(start: base.addingTimeInterval(from * 3600),
                         end: base.addingTimeInterval(to * 3600))
        }
        // Back to back: no cascade. A span inside a running one: one level.
        // After the inner one ends, a third inside the outer is level 1 again.
        #expect(CalendarLayout.cascadeDepths([span(10, 11), span(11, 13), span(12.25, 12.75),
                                              span(12.8, 12.9), span(14, 16)])
                == [0, 0, 1, 1, 0])
        // Each starts inside the last: the depth grows, up to the cap.
        #expect(CalendarLayout.cascadeDepths([span(0, 9), span(1, 9), span(2, 9), span(3, 9),
                                              span(4, 9)], maxDepth: 3)
                == [0, 1, 2, 3, 3])
    }

    // MARK: Collision clusters (#373)

    /// Blocks at 17pt minimum, as Day mode draws them.
    private func blocks(_ ranges: [(Double, Double)]) -> [CalendarLayout.BlockExtent] {
        ranges.map { CalendarLayout.BlockExtent(start: $0.0, end: $0.1, minHeight: 17) }
    }

    @Test func shortSpansInSequenceCollideAtASmallScale() {
        // Five 10-minute spans back to back from 13:00, then one an hour on.
        let b = blocks([(13, 13 + 1 / 6.0), (13 + 1 / 6.0, 13 + 2 / 6.0), (13 + 2 / 6.0, 13.5),
                        (13.5, 13 + 4 / 6.0), (13 + 4 / 6.0, 13 + 5 / 6.0), (15, 16)])
        // At 40pt/h a 10-minute span is 6.7pt but draws 17: each covers
        // the next. The five are one run, the later hour its own.
        let clusters = CalendarLayout.collisionClusters(b, hourHeight: 40)
        #expect(clusters.map(\.members) == [[0, 1, 2, 3, 4], [5]])
        #expect(clusters[0].shown.count <= 2)
        #expect(clusters[0].hidden.count == 5 - clusters[0].shown.count)
        #expect(clusters[1].shown == [5])
        // At 120pt/h each draws 20pt, taller than its 17pt minimum: no run.
        #expect(CalendarLayout.collisionClusters(b, hourHeight: 120).allSatisfy { $0.members.count == 1 })
        // The split scale is where 10 minutes holds 17pt.
        let split = CalendarLayout.splitHourHeight(b, members: [0, 1, 2, 3, 4])
        #expect(abs(split - 17 * 6) < 0.001)
        #expect(CalendarLayout.collisionClusters(b, hourHeight: split * 1.001).allSatisfy { $0.members.count == 1 })
    }

    @Test func overlappingTimesCascadeInsteadOfClustering() {
        // A three-hour span with three short ones inside it: the overlap
        // cascade draws them, to scale — no zoom would ever split a run
        // made of real overlap, so it is not one.
        let b = blocks([(10, 13), (10.5, 10.6), (11.5, 11.6), (12.5, 12.6)])
        let clusters = CalendarLayout.collisionClusters(b, hourHeight: 40)
        #expect(clusters.allSatisfy { $0.members.count == 1 })
    }

    @Test func aRunShowsItsLongestBlocks() {
        // 2-minute, 5-minute, 3-minute, 1-minute spans in a row at 40pt/h.
        let m = 1 / 60.0
        let b = blocks([(9, 9 + 2 * m), (9 + 2 * m, 9 + 7 * m), (9 + 7 * m, 9 + 10 * m),
                        (9 + 10 * m, 9 + 11 * m)])
        let clusters = CalendarLayout.collisionClusters(b, hourHeight: 40)
        #expect(clusters.count == 1)
        // The 5-minute block leads; the 3-minute one starts under its
        // frame, so it folds into the pill with the rest.
        #expect(clusters[0].shown == [1])
        #expect(clusters[0].hidden == [0, 2, 3])
    }

    @Test func aRunShowsTheSecondLongestWhenItIsClear() {
        // Short spans chained across 40 minutes at 40pt/h (17pt ≈ 25.5min):
        // the first and the last are the longest, far enough apart to draw.
        let m = 1 / 60.0
        let b = blocks([(9, 9 + 8 * m), (9 + 20 * m, 9 + 21 * m), (9 + 40 * m, 9 + 46 * m)])
        let clusters = CalendarLayout.collisionClusters(b, hourHeight: 40)
        #expect(clusters.map(\.members) == [[0, 1, 2]])
        #expect(clusters[0].shown == [0, 2])
        #expect(clusters[0].hidden == [1])
    }
}
#endif

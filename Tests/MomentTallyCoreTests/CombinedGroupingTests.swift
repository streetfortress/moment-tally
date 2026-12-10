// Apple-only (#85): these tests exercise the app layer in MomentTallyKit,
// which (like the SwiftUI beneath it) does not exist on Linux.
#if canImport(MomentTallyKit)
import Foundation
import Testing
@testable import MomentTallyKit
@testable import MomentTallyCore

/// An `across` breakdown's span→pair mapping (#109, per row since #291),
/// strict semantics: every span lands in exactly one "outer · inner" cell,
/// or in the remainder.
@Suite struct CombinedGroupingTests {

    /// The pair a span lands in, nil for the remainder.
    private func pair(_ tags: [SpanLabel], outer: String, inner: String) -> String? {
        let series = HistoryModel.series(for: tags, row: ChartBreakdown(key: outer, across: inner),
                                         tally: { _ in nil })
        return series == HistoryModel.remainderLabel ? nil : series
    }

    @Test func keyByKeyPairsTheTwoValues() {
        #expect(pair([SpanLabel(key: "proj", value: "infra"),
                      SpanLabel(key: "type", value: "coding")],
                     outer: "proj", inner: "type")
                == "infra · coding")
    }

    @Test func missingEitherDimensionExcludesTheSpan() {
        // Strict: only spans carrying BOTH keys land in a cell; the rest
        // go to the remainder, so the donut still adds up to the window.
        let projOnly = [SpanLabel(key: "proj", value: "infra")]
        #expect(pair(projOnly, outer: "proj", inner: "type") == nil)
        #expect(pair(projOnly, outer: "type", inner: "proj") == nil)
        #expect(pair([], outer: "proj", inner: "type") == nil)
    }

    @Test func emptyValuesReadNoValue() {
        // An empty tag value still matches its key, shown as the same
        // "(no value)" series the plain donuts use.
        #expect(pair([SpanLabel(key: "proj", value: ""),
                      SpanLabel(key: "type", value: "coding")],
                     outer: "proj", inner: "type")
                == "(no value) · coding")
        #expect(pair([SpanLabel(key: "proj", value: ""),
                      SpanLabel(key: "type", value: "")],
                     outer: "proj", inner: "type")
                == "(no value) · (no value)")
    }

    @Test func plainSeriesLabelIsTheValue() {
        let tags = [SpanLabel(key: "proj", value: "infra"), SpanLabel(key: "flag", value: "")]
        #expect(HistoryModel.seriesLabel(tags: tags, key: "proj") == "infra")
        #expect(HistoryModel.seriesLabel(tags: tags, key: "flag") == "(no value)")
        #expect(HistoryModel.seriesLabel(tags: tags, key: "type") == nil)
    }
}

/// The tally a span reads as (`tallyKey` rows): the Launcher's rule, first
/// set in order wins, and an unlabeled span reads as no tally.
@Suite struct TallySeriesTests {
    private let shoot = TagSet(name: "Wedding Shoot",
                               tags: [TagRow(key: "client", value: "hartleys"),
                                      TagRow(key: "type", value: "editing")])
    private let cooking = TagSet(name: "Cooking")
    private let jobs = TagSet(name: "Job Hunt", tags: [TagRow(key: "company", value: "")])

    private func tally(_ labels: [SpanLabel], quicks: [[TagRow]]? = nil) -> String? {
        let sets = [shoot, cooking, jobs]
        return HistoryModel.tallyName(for: labels, sets: sets,
                                      quicks: quicks ?? sets.map { _ in [] })
    }

    @Test func presetLabelsReadAsTheirSet() {
        #expect(tally([SpanLabel(key: "client", value: "hartleys"),
                       SpanLabel(key: "type", value: "editing")]) == "Wedding Shoot")
    }

    @Test func aSlotMatchesAnyValue() {
        #expect(tally([SpanLabel(key: "company", value: "acme")]) == "Job Hunt")
    }

    @Test func aQuickMarkReadsAsItsSet() {
        let quicks = [[], [TagRow(key: "recipe", value: "focaccia")], []]
        #expect(tally([SpanLabel(key: "recipe", value: "focaccia")], quicks: quicks) == "Cooking")
    }

    @Test func unlabeledAndUnclaimedSpansReadAsNoTally() {
        // Cooking has no presets, so it matches an empty span — but so would
        // every such set. A blank timer belongs to none of them.
        #expect(tally([]) == nil)
        #expect(tally([SpanLabel(key: "client", value: "hartleys")]) == nil)
    }

    @Test func aTallyRowPairsAndFallsToTheRemainder() {
        let row = ChartBreakdown(key: ChartBreakdown.tallyKey, across: "client")
        let labels = [SpanLabel(key: "company", value: "acme")]
        #expect(HistoryModel.series(for: labels, row: row, tally: { _ in "Job Hunt" })
                == HistoryModel.remainderLabel)   // no client
        #expect(HistoryModel.series(for: labels + [SpanLabel(key: "client", value: "acme")],
                                    row: row, tally: { _ in "Job Hunt" })
                == "Job Hunt · acme")
    }
}

/// The History tab's persisted setup (#291) round-trips through JSON with
/// the row ids intact, and an absent range stays absent.
@Suite struct HistorySetupTests {
    @Test func roundTripsRowsAndRange() throws {
        let rows = [ChartBreakdown(key: "type"),
                    ChartBreakdown(key: "project", across: "client")]
        let setup = HistorySetup(range: .days30, rows: rows)
        let data = try JSONEncoder().encode(setup)
        #expect(try JSONDecoder().decode(HistorySetup.self, from: data) == setup)
    }

    @Test func weekRangeEncodesAsAbsent() throws {
        let setup = HistorySetup(range: nil, rows: [ChartBreakdown(key: "type")])
        let data = try JSONEncoder().encode(setup)
        let decoded = try JSONDecoder().decode(HistorySetup.self, from: data)
        #expect(decoded.range == nil)
        #expect(decoded.rows.first?.across == nil)
    }
}
#endif

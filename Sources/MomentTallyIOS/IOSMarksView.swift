#if os(iOS)
import SwiftUI
import MomentTallyCore
import MomentTallyKit

/// The touch Mark Review (#69 on the Mac, its iOS shape here): every mark
/// key with the cardinality of its values, one screen per level instead of
/// the Mac's one nested list — keys, then a key's values, then a value's
/// moments. The Mac edits by drag and shift-click; here a value swipes to
/// Move (which covers a respelling, #340), and a value's moments select with the standard checks
/// and move from the bottom bar. Every edit stages; the staged bar under
/// each screen opens the sheet that approves the batch (`TagReviewModel`,
/// shared with the Mac).
///
/// Lives under History (a toolbar button on the phone, a canvas section on
/// iPad): it cleans the marks the charts count.
struct IOSMarksView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var review = model.review
        List {
            Section {
                ForEach(review.keyStats) { stat in
                    NavigationLink(value: MarksRoute.key(stat.key)) {
                        keyRow(stat)
                    }
                }
            } header: {
                VStack(alignment: .leading, spacing: 10) {
                    Picker(String(localized: .marksRange), selection: $review.range) {
                        ForEach(TrailingRange.allCases) { range in
                            Text(range.shortLabel).tag(range)
                        }
                    }
                    .pickerStyle(.segmented)
                    HStack(spacing: 6) {
                        Text(summary)
                        if review.isScanning {
                            ProgressView().controlSize(.mini)
                        }
                    }
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .textCase(nil)
                    if let error = review.errorMessage {
                        Text(error)
                            .font(.footnote)
                            .foregroundStyle(.red)
                            .textCase(nil)
                    }
                }
                .padding(.bottom, 6)
                .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0))
            }
        }
        .overlay {
            if review.keyStats.isEmpty && !review.isScanning {
                ContentUnavailableView(String(localized: .marksNoMarks), systemImage: "tag.slash",
                                       description: Text(.marksNoMomentInThis))
            }
        }
        .navigationTitle(String(localized: .commonMarks))
        .navigationBarTitleDisplayMode(.large)
        .refreshable { await review.scan() }
        .onChange(of: review.range) {
            Task { await review.scan() }
        }
        .task {
            // As on the Mac (#225): the first visit scans; later ones
            // rescan when an edit elsewhere made the snapshot stale.
            if !review.hasScanned { await review.scan() }
        }
        .rescansMarksWhenStale()
        .stagedChangesBar()
    }

    /// "17 keys · 236 moments · most values first".
    private var summary: String {
        let review = model.review
        return [String(localized: .commonKeyCount(review.keyStats.count)),
                String(localized: .commonMomentCount(review.scannedCount)),
                String(localized: .marksMostValuesFirst)].joined(separator: " · ")
    }

    private func keyRow(_ stat: KeyStat) -> some View {
        HStack(spacing: 12) {
            Circle()
                .fill(model.tagColor(for: stat.key))
                .frame(width: 10, height: 10)
            VStack(alignment: .leading, spacing: 1) {
                Text(stat.key)
                (Text(.commonValueCount(stat.values.count)) + Text(verbatim: " · ")
                 + Text(.commonMomentCount(stat.spanCount)))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            Text(formatDuration(stat.seconds))
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .accessibilityElement(children: .combine)
    }
}

/// A level of the Marks flow, pushed onto whichever NavigationStack hosts
/// it (the History tab's on the phone, the Marks canvas's on iPad).
enum MarksRoute: Hashable {
    case keys
    case key(String)
    case value(key: String, value: String)
}

/// The #225 freshness check, on every Marks screen rather than the first
/// alone. A screen deeper in the stack is the one that appears when the
/// user comes back from another tab — the keys screen under it never
/// re-appears, so a Log or Calendar edit made in between left the value
/// list showing the moment under its old mark. The moment sheet edits from
/// the value screen itself, so that screen must also follow
/// `spanDataVersion` while it's up.
private struct RescanMarksWhenStale: ViewModifier {
    @Environment(AppModel.self) private var model

    func body(content: Content) -> some View {
        content
            .task { await model.review.rescanIfStale() }
            .onChange(of: model.spanDataVersion) {
                Task { await model.review.rescanIfStale() }
            }
    }
}

extension View {
    func rescansMarksWhenStale() -> some View {
        modifier(RescanMarksWhenStale())
    }

    /// The Marks flow's destinations, for the stack that hosts it.
    func marksDestinations() -> some View {
        navigationDestination(for: MarksRoute.self) { route in
            switch route {
            case .keys: IOSMarksView()
            case .key(let key): IOSMarkKeyView(key: key)
            case .value(let key, let value): IOSMarkValueView(key: key, value: value)
            }
        }
    }
}
#endif

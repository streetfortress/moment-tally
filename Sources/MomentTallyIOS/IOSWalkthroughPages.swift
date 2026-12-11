#if os(iOS)
import SwiftUI
import Charts
import MomentTallyCore
import MomentTallyKit

// The walkthrough's pages for `IOSOnboardingView`, one per Mac page in
// `WalkthroughView`, with the same copy where the copy is not about a
// mouse. The create page has its own file (`IOSStarterTalliesPage`).
// Grouped in one file like the Mac's: each page is a small view that only
// the pager shows.

// MARK: - Page 1: a moment is its marks

/// A working rendition of a running timer: tap ⨯ to drop a mark, the
/// pencil to edit marks and note, stop/play to toggle. Writes only the
/// walkthrough's mockup, never the user's data.
struct IOSMarksPage: View {
    @Bindable var walkthrough: WalkthroughModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var baseElapsed: TimeInterval = 42 * 60 + 17
    @State private var runningSince: Date? = Date()
    @State private var editing = false
    @State private var tagDrafts: [TagRow] = []
    @State private var noteDraft = ""

    private enum EditorField: Hashable {
        case key(UUID), value(UUID), note
    }
    @FocusState private var focusedField: EditorField?

    private var anim: Animation? { reduceMotion ? nil : .snappy }

    var body: some View {
        IOSWalkthroughPage(page: .marks, title: "A timer is nothing without its marks",
                           subtitle: "No folders, no project tree — a timer records a stretch of time plus key: value marks and notes. This one is live: try it.") {
            VStack(alignment: .leading, spacing: 14) {
                mockTimerCard
                Text(walkthrough.mockupSummary)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Text("You can always start a blank timer and mark it later, if you want.")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
        }
    }

    private var mockTimerCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(runningSince == nil ? "Stopped" : "Running")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    elapsedText
                }
                Spacer(minLength: 0)
                Button(editing ? "Close Editor" : "Edit Marks and Note",
                       systemImage: "pencil") {
                    editing ? cancelEditing() : beginEditing()
                }
                .labelStyle(.iconOnly)
                .buttonStyle(.bordered)
                .buttonBorderShape(.circle)
                Button(runningSince == nil ? "Start Again" : "Stop",
                       systemImage: runningSince == nil ? "play.fill" : "stop.fill",
                       action: toggleTimer)
                    .labelStyle(.iconOnly)
                    .buttonStyle(.bordered)
                    .buttonBorderShape(.circle)
                    .tint(runningSince == nil ? nil : .orange)
            }
            if walkthrough.mockupLabels.isEmpty {
                Text("No marks")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                FlowLayout(spacing: 6) {
                    ForEach(walkthrough.mockupLabels, id: \.self) { label in
                        removablePill(label)
                    }
                }
            }
            if !editing, !walkthrough.mockupNote.isEmpty {
                Text(walkthrough.mockupNote)
                    .font(.callout)
                    .italic()
                    .foregroundStyle(.secondary)
            }
            if editing {
                mockEditor
            }
        }
        .padding(14)
        .background(.fill.quaternary, in: RoundedRectangle(cornerRadius: 14))
    }

    @ViewBuilder
    private var elapsedText: some View {
        if let since = runningSince {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                Text(Self.clock(baseElapsed + max(0, context.date.timeIntervalSince(since))))
                    .font(.title2.monospacedDigit())
                    .foregroundStyle(.orange)
            }
        } else {
            Text(Self.clock(baseElapsed))
                .font(.title2.monospacedDigit())
                .foregroundStyle(.secondary)
        }
    }

    private static func clock(_ elapsed: TimeInterval) -> String {
        let seconds = Int(elapsed)
        return String(format: "%d:%02d:%02d", seconds / 3600, (seconds / 60) % 60, seconds % 60)
    }

    private func toggleTimer() {
        if let since = runningSince {
            baseElapsed += max(0, Date().timeIntervalSince(since))
            runningSince = nil
        } else {
            runningSince = Date()
        }
    }

    /// The pill with its own ⨯ — a touch-sized remove target, since a
    /// phone has no hover to reveal one.
    private func removablePill(_ label: SpanLabel) -> some View {
        let color = WalkthroughModel.color(key: label.key, value: label.value)
        return Button {
            withAnimation(anim) { walkthrough.removeMockup(label) }
            // Keep an open editor in step, or its next commit would
            // resurrect the pill.
            tagDrafts.removeAll { $0.key == label.key && $0.value == label.value }
        } label: {
            HStack(spacing: 5) {
                Text("\(label.key): \(label.value)")
                Image(systemName: "xmark")
                    .font(.caption2.weight(.bold))
                    .opacity(0.7)
            }
            .font(.footnote)
            .lineLimit(1)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(Capsule().fill(color))
            .foregroundStyle(color.contrastingTextColor)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(label.key): \(label.value)")
        .accessibilityHint("Removes this mark")
    }

    /// The real editor's rows, minus the color picker — that writes the
    /// user's palette, which the walkthrough must not touch. Every focus
    /// move commits, so the pills above always mirror the fields.
    private var mockEditor: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach($tagDrafts) { $tag in
                HStack(spacing: 6) {
                    TagColorChip(color: WalkthroughModel.color(key: tag.key, value: tag.value))
                    TextField("key", text: $tag.key)
                        .textFieldStyle(.roundedBorder)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .frame(width: LabelEditorStyle.keyFieldWidth)
                        .focused($focusedField, equals: .key(tag.id))
                        .onSubmit(commitEdits)
                    Text(":").foregroundStyle(.secondary)
                    TextField("value", text: $tag.value)
                        .textFieldStyle(.roundedBorder)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .focused($focusedField, equals: .value(tag.id))
                        .onSubmit(commitEdits)
                    Button("Remove Mark", systemImage: "minus.circle.fill", role: .destructive) {
                        // Read the id first — reading the binding inside
                        // the predicate re-enters the array's exclusive
                        // access and traps.
                        let id = tag.id
                        tagDrafts.removeAll { $0.id == id }
                        commitEdits()
                    }
                    .labelStyle(.iconOnly)
                    .foregroundStyle(.red)
                    .buttonStyle(.borderless)
                }
            }
            Button("Add Mark", systemImage: "plus") {
                tagDrafts.append(TagRow())
            }
            .buttonStyle(.borderless)
            TextField("Add a note…", text: $noteDraft)
                .textFieldStyle(.roundedBorder)
                .focused($focusedField, equals: .note)
                .onSubmit(saveEdits)
            HStack {
                Spacer()
                Button("Cancel", action: cancelEditing)
                Button("Done", action: saveEdits)
                    .buttonStyle(.borderedProminent)
            }
        }
        .onChange(of: focusedField) { _, _ in commitEdits() }
    }

    private func beginEditing() {
        let rows = walkthrough.mockupLabels.map { TagRow(key: $0.key, value: $0.value) }
        tagDrafts = rows.isEmpty ? [TagRow()] : rows
        noteDraft = walkthrough.mockupNote
        withAnimation(anim) { editing = true }
    }

    private func cancelEditing() {
        focusedField = nil
        withAnimation(anim) { editing = false }
    }

    private func commitEdits() {
        withAnimation(anim) {
            walkthrough.commitMockup(labels: tagDrafts.labels, note: noteDraft)
        }
    }

    private func saveEdits() {
        commitEdits()
        cancelEditing()
    }
}

// MARK: - Page 2: marks aggregate

struct IOSAggregatePage: View {
    @Bindable var walkthrough: WalkthroughModel

    var body: some View {
        IOSWalkthroughPage(page: .aggregate, title: "Marks group up",
                           subtitle: "This is what a typical week of marked moments looks like. See where time was spent simply by grouping these marks together.") {
            VStack(alignment: .leading, spacing: 18) {
                IOSMiniCharts(walkthrough: walkthrough)
                Text("Colors follow marks around: the same color on the marks and in the charts. Customize colors to your liking in Settings!")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                weekList
            }
        }
    }

    private var weekList: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("The week")
                .font(.subheadline.weight(.semibold))
            let byDay = Dictionary(grouping: walkthrough.spans, by: \.day)
            ForEach(byDay.keys.sorted(), id: \.self) { day in
                HStack(alignment: .top, spacing: 8) {
                    Text(walkthrough.date(day: day), format: .dateTime.weekday(.abbreviated))
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                        .frame(width: 36, alignment: .leading)
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(byDay[day] ?? []) { span in
                            HStack(alignment: .firstTextBaseline, spacing: 6) {
                                Text(formatDuration(span.seconds))
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(.tertiary)
                                    .frame(width: 44, alignment: .trailing)
                                FlowLayout(spacing: 4) {
                                    ForEach(span.labels, id: \.self) { label in
                                        TagPill(key: label.key, value: label.value,
                                                color: WalkthroughModel.color(key: label.key,
                                                                              value: label.value))
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}

/// The donut + stacked daily bar over the shared week — the same pane on
/// pages 2 and 4, so a corruption carries over visibly. Page 2 shows the
/// group-by picker; page 4 pins `fixedKey` to the key each smell damages
/// best.
struct IOSMiniCharts: View {
    @Bindable var walkthrough: WalkthroughModel
    var fixedKey: String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var key: String { fixedKey ?? walkthrough.groupKey }

    var body: some View {
        let totals = walkthrough.totals(by: key)
        let colors = walkthrough.colorMap(for: totals, key: key)
        VStack(alignment: .leading, spacing: 12) {
            if fixedKey == nil {
                // Segments while the four clean keys fit a phone's width; a
                // smell left on from page 4 can add `proj` or `work`, and
                // six segments cannot fit, so the picker turns into a menu.
                if walkthrough.groupableKeys.count <= 4 {
                    groupPicker.pickerStyle(.segmented)
                } else {
                    LabeledContent("Group by") {
                        groupPicker.pickerStyle(.menu)
                    }
                    .font(.callout)
                }
            } else {
                (Text("Grouped by ").foregroundStyle(.secondary)
                    + Text(key).fontWeight(.semibold))
                    .font(.caption)
            }
            HStack(alignment: .center, spacing: 16) {
                donut(totals, colors: colors)
                legend(totals, colors: colors)
            }
            dailyBar(colors: colors)
        }
        .padding(14)
        .background(.fill.quaternary, in: RoundedRectangle(cornerRadius: 14))
    }

    private var groupPicker: some View {
        Picker("Group by", selection: animatedGroupKey) {
            ForEach(walkthrough.groupableKeys, id: \.self) { key in
                Text(key).tag(key)
            }
        }
    }

    private var animatedGroupKey: Binding<String> {
        Binding(get: { walkthrough.groupKey },
                set: { key in
                    withAnimation(reduceMotion ? nil : .smooth) { walkthrough.groupKey = key }
                })
    }

    private func donut(_ totals: [SeriesTotal], colors: [String: Color]) -> some View {
        let missing = walkthrough.missingSeconds(for: key)
        return Chart(totals) { item in
            SectorMark(angle: .value("Time", item.seconds),
                       innerRadius: .ratio(0.62),
                       angularInset: 1.5)
                .foregroundStyle(colors[item.label] ?? .gray)
                .cornerRadius(2)
        }
        .chartLegend(.hidden)
        .frame(width: 130, height: 130)
        .overlay {
            if missing > 0 {
                VStack(spacing: 0) {
                    Text("time missing")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Text("~\(Int((missing / 3600).rounded()))h")
                        .font(.subheadline.monospacedDigit().weight(.semibold))
                }
            }
        }
    }

    private func legend(_ totals: [SeriesTotal], colors: [String: Color]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(totals.prefix(8)) { item in
                HStack(spacing: 6) {
                    Circle()
                        .fill(colors[item.label] ?? .gray)
                        .frame(width: 8, height: 8)
                    Text(item.label)
                        .font(.caption)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    Text(formatDuration(item.seconds))
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
            if totals.count > 8 {
                Text("+\(totals.count - 8) more")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func dailyBar(colors: [String: Color]) -> some View {
        Chart(walkthrough.dailyTotals(by: key)) { item in
            BarMark(x: .value("Day", item.day, unit: .day),
                    y: .value("Hours", item.seconds / 3600))
                .foregroundStyle(colors[item.label] ?? .gray)
                .cornerRadius(2)
        }
        .chartLegend(.hidden)
        .chartXScale(domain: walkthrough.weekInterval.start...walkthrough.weekInterval.end)
        .chartXAxis {
            AxisMarks(values: .stride(by: .day)) { _ in
                AxisValueLabel(format: .dateTime.weekday(.narrow), centered: true)
            }
        }
        .chartYAxis(.hidden)
        .frame(height: 90)
    }
}

// MARK: - Page 3: marking schemes

struct IOSSchemesPage: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private struct Scheme {
        let keys: [String]
        let caption: String
    }

    private static let schemes: [Scheme] = [
        Scheme(keys: ["book"],
               caption: "A simple 'book' mark can track any number of books."),
        Scheme(keys: ["project", "type"],
               caption: "Two marks can cover most general types of work."),
        Scheme(keys: ["project", "deliverable", "client", "type"],
               caption: "Four marks can cover complex workflows."),
    ]

    @State private var schemeIndex = 0

    var body: some View {
        IOSWalkthroughPage(page: .schemes, title: "Marking schemes",
                           subtitle: "Don't overcomplicate it — a timer that accumulates half a dozen or more marks gets complicated fast.") {
            VStack(alignment: .leading, spacing: 16) {
                rotatingSchemes
                Text("Things will pop up that feel like they should be a mark but don't fit your scheme — write those as notes instead:")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                dilemmaCard
                Label {
                    Text("Mark Review shows when notes develop a trend — problem: this, problem: that. If you notice that happening, it's okay to add to your scheme. Decide what works best in your workflow.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } icon: {
                    Image(systemName: "stethoscope")
                        .foregroundStyle(.tint)
                }
                Text("Moment Tally lets you save custom marking schemes as Tallies — that's next.")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
        }
    }

    /// One scheme's key pills over its caption, cycling every few seconds.
    /// The cycle runs under Reduce Motion too (it is content); only the
    /// cross-fade goes.
    private var rotatingSchemes: some View {
        ZStack {
            let scheme = Self.schemes[schemeIndex]
            VStack(spacing: 10) {
                FlowLayout(spacing: 10) {
                    ForEach(scheme.keys, id: \.self) { key in
                        keyPill(key)
                    }
                }
                Text(scheme.caption)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .id(schemeIndex)
            .transition(.opacity)
        }
        .frame(maxWidth: .infinity, minHeight: 70)
        .padding(.vertical, 8)
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(3))
                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.5)) {
                    schemeIndex = (schemeIndex + 1) % Self.schemes.count
                }
            }
        }
    }

    private var dilemmaCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("“I'm editing the wedding album but went down a rabbit hole recovering the second shooter's corrupted memory card — should I mark it problem: corrupted-card?”")
                .font(.callout.italic())
                .foregroundStyle(.secondary)
            (Text("No — ").fontWeight(.semibold)
                + Text("this information is better suited for a Note. Notes stick with the moment, so the context is preserved without complicating the scheme."))
                .font(.caption)
                .foregroundStyle(.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("1:12:07")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.tertiary)
                VStack(alignment: .leading, spacing: 3) {
                    FlowLayout(spacing: 4) {
                        TagPill(key: "project", value: "wedding-shoot",
                                color: WalkthroughModel.color(key: "project", value: "wedding-shoot"))
                        TagPill(key: "deliverable", value: "album",
                                color: WalkthroughModel.color(key: "deliverable", value: "album"))
                    }
                    Text("Rabbit hole: recovering the corrupted memory card.")
                        .font(.caption)
                        .italic()
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.vertical, 6)
        }
        .padding(14)
        .background(.fill.quaternary, in: RoundedRectangle(cornerRadius: 14))
    }

    private func keyPill(_ key: String) -> some View {
        let color = WalkthroughModel.keyColor(key)
        return Text("\(key):")
            .font(.callout.weight(.medium))
            .lineLimit(1)
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(Capsule().fill(color))
            .foregroundStyle(color.contrastingTextColor)
    }
}

// MARK: - Page 4: why schemes fail

/// The four smells as cards under the pinned charts. A tap corrupts the
/// week (or heals it) and scrolls the charts back into view, so the
/// effect is never off screen on a phone.
struct IOSSmellsPage: View {
    @Bindable var walkthrough: WalkthroughModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let chartsID = "charts"

    var body: some View {
        ScrollViewReader { proxy in
            IOSWalkthroughPage(page: .smells, title: "Why schemes fail",
                               subtitle: "Four ways a marking scheme goes wrong — Moment Tally helps you dodge all of these by defining your marks up front. Tap a card to corrupt the week; tap it again and the charts heal.") {
                VStack(alignment: .leading, spacing: 12) {
                    VStack(alignment: .leading, spacing: 10) {
                        IOSMiniCharts(walkthrough: walkthrough,
                                      fixedKey: walkthrough.activeSmell?.demoKey ?? "project")
                        detail
                    }
                    .id(Self.chartsID)
                    ForEach(WalkthroughModel.SchemaSmell.allCases) { smell in
                        smellCard(smell) {
                            withAnimation(reduceMotion ? nil : .smooth) {
                                proxy.scrollTo(Self.chartsID, anchor: .top)
                            }
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var detail: some View {
        if let smell = walkthrough.activeSmell {
            smellDetail(smell)
        } else {
            Label {
                Text("A healthy scheme: every mark lands in a slice, and both charts tell one story.")
                    .foregroundStyle(.secondary)
            } icon: {
                Image(systemName: "checkmark.circle")
                    .foregroundStyle(.green)
            }
            .font(.caption)
        }
    }

    @ViewBuilder
    private func smellDetail(_ smell: WalkthroughModel.SchemaSmell) -> some View {
        switch smell {
        case .fusedFacts:
            VStack(alignment: .leading, spacing: 6) {
                Text("“How much meeting time across all projects?”")
                    .font(.caption.weight(.semibold))
                FlowLayout(spacing: 4) {
                    ForEach(walkthrough.fusedExamples, id: \.self) { label in
                        TagPill(key: label.key, value: label.value,
                                color: WalkthroughModel.color(key: label.key, value: label.value))
                    }
                }
                Text("These meetings sit greyed in the charts — fused inside work:, where type: meeting can't match them.")
                    .font(.caption)
                    .foregroundStyle(.red)
            }
        case .driftingKeys:
            let pct = Int((walkthrough.missingSeconds(for: "project")
                / max(walkthrough.weekTotalSeconds, 1) * 100).rounded())
            Text("You queried project: — but \(pct)% of your time was accidentally marked proj:. It rides along here greyed out as missing time; the real History tab would simply drop it.")
                .font(.caption)
                .foregroundStyle(.red)
        default:
            Text(smell.sideEffect)
                .font(.caption)
                .foregroundStyle(.red)
        }
    }

    private func smellCard(_ smell: WalkthroughModel.SchemaSmell,
                           reveal: @escaping () -> Void) -> some View {
        let active = walkthrough.activeSmell == smell
        return Button {
            withAnimation(reduceMotion ? nil : .smooth) {
                // Radio semantics: one corruption at a time reads cleanly.
                walkthrough.activeSmell = active ? nil : smell
            }
            reveal()
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(smell.title)
                        .font(.callout.weight(.semibold))
                    Spacer()
                    Image(systemName: active ? "exclamationmark.triangle.fill" : "circle.dashed")
                        .foregroundStyle(active ? AnyShapeStyle(.red) : AnyShapeStyle(.tertiary))
                        .accessibilityHidden(true)
                }
                Text(smell.symptom)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if !smell.examples.isEmpty {
                    FlowLayout(spacing: 8) {
                        ForEach(smell.examples, id: \.label) { example in
                            HStack(spacing: 3) {
                                Image(systemName: example.good ? "checkmark" : "xmark")
                                    .font(.caption2.weight(.bold))
                                    .foregroundStyle(example.good ? AnyShapeStyle(.green)
                                                                  : AnyShapeStyle(.red))
                                Text(example.label)
                                    .font(.caption2.monospaced())
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                (Text("Fix  ").foregroundStyle(.tint).bold() + Text(smell.fix))
                    .font(.caption)
                    .foregroundStyle(.primary)
            }
            .multilineTextAlignment(.leading)
            .padding(12)
            .padding(.leading, 4)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .background(.fill.quaternary)
            .overlay(alignment: .leading) {
                Rectangle()
                    .fill(.red.opacity(active ? 0.9 : 0.3))
                    .frame(width: 3)
            }
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12)
                .strokeBorder(.red.opacity(active ? 0.5 : 0)))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(active ? .isSelected : [])
        .accessibilityHint(active ? "Heals the week" : "Corrupts the week")
    }
}

// MARK: - Page 5: tallies, the anatomy

/// One mock quick-start card wearing all three moving parts — baked-in
/// marks, a valueless mark, quick marks — each tagged with a numbered
/// callout. Live like the launcher's cards: the card body starts plain, a
/// chip starts with that quick mark, and every start focuses the valueless
/// mark's field. All mock — nothing is written.
struct IOSTalliesConceptPage: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private struct Quick: Hashable {
        let key: String
        let value: String
    }

    private static let baked = SpanLabel(key: "project", value: "rebrand")
    private static let valuelessKey = "deliverable"
    private static let quicks = [Quick(key: "type", value: "design"),
                                 Quick(key: "type", value: "revisions"),
                                 Quick(key: "type", value: "invoicing")]

    @State private var applied: Quick?
    @State private var valueDraft = ""
    /// The live field's height, which the preview's pills match.
    @State private var fieldHeight: CGFloat?
    @FocusState private var valueFocused: Bool

    var body: some View {
        IOSWalkthroughPage(page: .tallies, title: "Tallies",
                           subtitle: "Save your marking scheme as named tallies that start with one tap. This mock tally wears all three moving parts — it's live, tap around.") {
            VStack(alignment: .leading, spacing: 18) {
                mockCard
                preview
                legend
                Text("A tally can even be nothing but quick marks — a tidy home for hobbies: book:, game:, show:. Up next: create your own.")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
        }
    }

    private var mockCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                start(applying: nil)
            } label: {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Client Rebrand")
                        .font(.headline)
                    FlowLayout(spacing: 4) {
                        badge(1).padding(.trailing, 2)
                        TagPill(key: Self.baked.key, value: Self.baked.value,
                                color: WalkthroughModel.color(key: Self.baked.key,
                                                              value: Self.baked.value))
                        TagPill(key: Self.valuelessKey, value: "",
                                color: WalkthroughModel.keyColor(Self.valuelessKey))
                        badge(2).padding(.leading, 2)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Client Rebrand")
            .accessibilityHint("Starts with the tally's marks")
            FlowLayout(spacing: 6) {
                badge(3).padding(.trailing, 2)
                ForEach(Self.quicks, id: \.self) { quick in
                    Button("+\(quick.value)") { start(applying: quick) }
                        .buttonStyle(QuickLabelChipStyle(
                            color: WalkthroughModel.color(key: quick.key, value: quick.value),
                            filled: applied == quick))
                        .accessibilityLabel("Start with \(quick.key): \(quick.value)")
                }
            }
        }
        .padding(14)
        .background(.fill.quaternary, in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14)
            .strokeBorder(Color.accentColor, lineWidth: 1.5))
    }

    /// Every tap is a fresh mock start: apply (or clear) the quick mark,
    /// blank the valueless field, and focus it.
    private func start(applying quick: Quick?) {
        withAnimation(reduceMotion ? nil : .snappy) { applied = quick }
        valueDraft = ""
        valueFocused = true
    }

    private func badge(_ number: Int) -> some View {
        Text("\(number)")
            .font(.caption2.weight(.bold).monospacedDigit())
            .frame(width: 17, height: 17)
            .background(Circle().strokeBorder(Color.accentColor, lineWidth: 1))
            .accessibilityHidden(true)
    }

    private var legend: some View {
        VStack(alignment: .leading, spacing: 12) {
            legendRow(1, "Baked-in marks",
                      "The tally's main marks. Tapping the card starts a timer with just the tally's own marks.")
            legendRow(2, "A valueless mark",
                      "Sometimes you don't know what the mark should be until you're ready to start a timer. Leave the value field blank, then just type or paste the value when starting a timer.")
            legendRow(3, "Quick marks",
                      "An optional extra mark as you start. Useful for dividing up time into sub categories.")
        }
    }

    private func legendRow(_ number: Int, _ title: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            badge(number).padding(.top, 1)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.callout.weight(.semibold))
                Text(text)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }

    /// The timer a tap would start, with the valueless mark as a live
    /// field — typing into it proves the prompt-per-start workflow.
    private var preview: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("One tap starts:")
                .font(.caption)
                .foregroundStyle(.secondary)
            FlowLayout(spacing: 4) {
                previewPill(key: Self.baked.key, value: Self.baked.value)
                HStack(spacing: 3) {
                    Text("\(Self.valuelessKey):")
                    TextField("logo-v2", text: $valueDraft)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .focused($valueFocused)
                        .frame(width: 80)
                }
                .font(.caption)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .overlay(Capsule().strokeBorder(WalkthroughModel.keyColor(Self.valuelessKey)))
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: {
                    fieldHeight = $0
                }
                if let applied {
                    previewPill(key: applied.key, value: applied.value)
                }
            }
        }
    }

    /// A `TagPill` at the live field's size — caption type, and the field's
    /// measured height (a text field stands taller than its text) — so the
    /// preview row reads as one height.
    private func previewPill(key: String, value: String) -> some View {
        let color = WalkthroughModel.color(key: key, value: value)
        return Text(value.isEmpty ? key : "\(key): \(value)")
            .font(.caption)
            .lineLimit(1)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .frame(minHeight: fieldHeight)
            .background(Capsule().fill(color))
            .foregroundStyle(color.contrastingTextColor)
    }
}

// MARK: - Page 7: where things live

/// The Mac's surfaces page, mapped to where each surface lives on iOS:
/// the four tabs, then the ⋯ menu's sheets.
struct IOSSurfacesPage: View {
    var replay = false

    private struct Surface: Identifiable {
        let symbol: String
        let name: String
        let blurb: String
        var id: String { name }
    }

    private static let surfaces: [Surface] = [
        Surface(symbol: "square.grid.2x2", name: "Launch",
                blurb: "Saved tallies as one-tap cards, plus your running timers — stop them, add notes, or change marks on the fly."),
        Surface(symbol: "list.bullet.rectangle", name: "Log",
                blurb: "Review and freely edit moments after the fact: because real work overlaps, gets interrupted, and needs correcting."),
        Surface(symbol: "calendar", name: "Calendar",
                blurb: "Your week laid out hour by hour. Overlapping timers share columns, so multitasking is visible instead of hidden."),
        Surface(symbol: "chart.pie", name: "History",
                blurb: "Visualize your moments with group-by based aggregations."),
        Surface(symbol: "pencil.line", name: "Marks",
                blurb: "Merge drifted keys and stray values, under History. Catch these outliers and correct them before they impact downstream."),
        Surface(symbol: TagSet.markSymbol, name: "Tallies",
                blurb: "Name and edit the tallies behind one-tap timers, from the ⋯ menu. Set up quick marks to fit your workflow."),
        Surface(symbol: "gear", name: "Settings",
                blurb: "Sync, colors, and everything else, also in the ⋯ menu."),
    ]

    var body: some View {
        IOSWalkthroughPage(page: .surfaces, title: "Where things live",
                           subtitle: "Everything you just did in miniature has a real place in the app.") {
            VStack(alignment: .leading, spacing: 14) {
                ForEach(Self.surfaces) { surface in
                    HStack(alignment: .top, spacing: 12) {
                        Group {
                            if surface.symbol == TagSet.markSymbol {
                                TallyMarkIcon(size: 24, inset: Brand.symbolInset)
                            } else {
                                Image(systemName: surface.symbol)
                                    .font(.title3)
                            }
                        }
                        .foregroundStyle(.tint)
                        .frame(width: 28)
                        .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(surface.name)
                                .font(.callout.weight(.semibold))
                            Text(surface.blurb)
                                .font(.callout)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .accessibilityElement(children: .combine)
                }
                Link(destination: URL(string: "https://moment-tally.com/docs/marks")!) {
                    Label("Read the full marking guide", systemImage: "book")
                }
                .font(.callout)
                .padding(.top, 4)
                Text(replay
                     ? "Replay the tour any time from Help."
                     : "Tap Get Started to finish — you'll land on the launcher, with whatever tallies you just created ready to start.")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
        }
    }
}
#endif

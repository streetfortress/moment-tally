#if os(iOS)
import SwiftUI
import MomentTallyCore
import MomentTallyKit

/// The launcher surface, container-agnostic (#126): running timers, the
/// blank-timer row, and the quick-start card grid, re-columned to whatever
/// width it's given. A card with quick marks opens them on a glass panel
/// floated over the grid (#299); the grid itself does not move. The iPhone home wraps it in a NavigationStack with a
/// toolbar; the iPad split root embeds it as the leading column with
/// section buttons below. Owns the scroll, the column math, the shared
/// edit-session sheet, and pull-to-refresh.
struct LauncherSurface: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openAppSection) private var openAppSection
    @Environment(\.scenePhase) private var scenePhase
    /// The card whose quick marks are open (#255) — grid state, since the
    /// grid floats the panel over that card and its neighbor (#299).
    @State private var expandedID: TagSet.ID?
    /// The running span whose editor this surface presented as a sheet.
    /// The sheet shows only for sessions opened *here* (a running row, the
    /// blank timer, a value-less start with #395's setting on): the Log's expanded row and the
    /// root's moment sheet claim the same shared session, and a sheet
    /// popping over them would fight their editor.
    @State private var sheetSpanID: TimeSpan.ID?
    /// Arrange mode (#289), the home-screen idiom: a long press on any
    /// card makes every card jiggle; then a drag on a card moves it and a
    /// tap opens it in the Tallies editor. Done, or a tap off the cards,
    /// ends it. It replaced the Reorder sheet.
    @State private var arranging = false
    /// Mid-drag display order while arranging — the Mac grid's draft: the
    /// model, and the persist behind it, is written once, on the drop.
    @State private var draft: [TagSet]?
    /// Haptic triggers (#352): one tick per start this surface makes (a
    /// card, a chip, the blank timer) and per stop from a running row. A
    /// card's own stop tap plays its haptic in `TagSetCard`. Counters, not
    /// the timer count, so a sync that adds or drops a timer stays silent.
    @State private var starts = 0
    @State private var stops = 0
    /// And one tick each time the quick-mark panel flips (#299): open on a
    /// card's tap, shut on a dismissal. The reference is the system
    /// toggle, which ticks once as its thumb changes sides, both ways. A
    /// panel that closes because a chip started a timer, or because
    /// arrange mode began, stays out of this count: the start and the
    /// grab already have their own haptics, and two at once blur.
    @State private var panelFlips = 0

    /// The floating blank-timer button's side inset: the iPhone tab bar's
    /// own, so the button lines up with the bar under it.
    private static let floatingInset: CGFloat = 22
    private static let minCardWidth: CGFloat = 150
    private static let spacing: CGFloat = 12
    /// One closed card's vertical stride, for the reorder drag: the card's
    /// `minHeight` 96 plus the grid spacing. No card is open while
    /// arranging, so every row has this height.
    private static let rowStride: CGFloat = 96 + spacing
    /// The quick-mark panel's lift (#299): slow enough to see the glass
    /// stretch, with the bounce that carries it a little past its frame.
    private static let lift: Animation = .spring(duration: 0.5, bounce: 0.25)
    /// And its way back: shorter, no bounce. A close is not the event.
    private static let settle: Animation = .smooth(duration: 0.3)

    /// Non-nil embeds the surface as one section of a scroll an ancestor
    /// owns (#280, the portrait arrangement): no ScrollView of its own,
    /// natural height, columns from the given width — a GeometryReader
    /// has no height to offer inside someone else's scroll. Nil is the
    /// standalone surface that measures and scrolls itself.
    var embeddedWidth: CGFloat? = nil

    var body: some View {
        Group {
            if let width = embeddedWidth {
                // No bottom edge of its own to pin to inside an ancestor's
                // scroll: the blank timer closes the section instead.
                VStack(spacing: 0) {
                    content(width: width)
                    bottomButton
                        .padding([.horizontal, .bottom], Self.spacing)
                }
            } else {
                GeometryReader { geo in
                    ScrollView {
                        content(width: geo.size.width)
                    }
                }
                .refreshable { await model.refresh() }
                // Pinned to the bottom edge, in thumb reach above the tab
                // bar, however far the card grid scrolls (Paper "iOS
                // launcher", revised frame).
                .safeAreaInset(edge: .bottom) {
                    bottomButton
                        // Inset to the tab bar's width, so the two read
                        // as one stack of floating controls.
                        .padding(.horizontal, Self.floatingInset)
                        .padding(.bottom, 8)
                }
            }
        }
        // The one shared edit session, as a sheet: tap a running row to
        // open it; dismissing by swipe commits, like the popover closing
        // (#70's "drafts must survive teardown" lesson — commits go
        // through the model's one funnel either way).
        .sheet(isPresented: Binding(
            get: { sheetSpanID != nil && model.editSession?.spanID == sheetSpanID },
            set: { shown in
                if !shown {
                    sheetSpanID = nil
                    if model.editSession != nil {
                        Task { await model.finishEditing() }
                    }
                }
            }
        )) {
            IOSSpanEditorSheet()
                .presentationDetents([.medium, .large])
                // Glass at the medium detent let the cards show through
                // the form; the grouped backing keeps its text legible.
                .presentationBackground(Color(.systemGroupedBackground))
        }
        .task { await model.refresh() }
        // The press reads as "grabbed" before the cards start to move.
        .sensoryFeedback(.impact(weight: .medium), trigger: arranging) { _, now in now }
        .sensoryFeedback(.start, trigger: starts)
        .sensoryFeedback(.stop, trigger: stops)
        // Light and crisp, as a switch is: the glass is a small thing
        // changing state, not a weight landing.
        .sensoryFeedback(.impact(weight: .light), trigger: panelFlips)
        // Leaving the launcher (another tab, the app to the background)
        // ends the mode, as it does on the home screen.
        .onDisappear { endArranging() }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { endArranging() }
        }
    }

    private func content(width: CGFloat) -> some View {
        let content = width - Self.spacing * 2
        let columns = max(1, Int((content + Self.spacing)
                                 / (Self.minCardWidth + Self.spacing)))
        let slotWidth = (content - Self.spacing * CGFloat(columns - 1))
                        / CGFloat(columns)
        return VStack(alignment: .leading, spacing: Self.spacing) {
            runningSection
            quickStartSection(columns: columns,
                              columnStride: slotWidth + Self.spacing)
            if let error = model.errorMessage {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
            }
        }
        .padding(Self.spacing)
        // A tap on the surface outside any card collapses the open one
        // without starting (#255), or ends arrange mode (#289); cards' own
        // buttons win over this.
        .contentShape(Rectangle())
        .onTapGesture {
            if arranging {
                endArranging()
            } else if expandedID != nil {
                dismissPanel()
            }
        }
    }

    /// Close the quick-mark panel without a haptic of its own: for a close
    /// that follows from something else (a start, arrange mode).
    private func collapse() {
        withAnimation(Self.settle) { expandedID = nil }
    }

    /// The person closed the panel and nothing else happened: a tap off
    /// it, a tap on it off a chip, VoiceOver's escape. The toggle's tick.
    private func dismissPanel() {
        guard expandedID != nil else { return }
        panelFlips += 1
        collapse()
    }

    // MARK: Arrange mode

    /// The long press (#289): fold any open card and start the jiggle.
    /// A running card enters the mode too — the set's order and its
    /// editor do not depend on the timer.
    private func beginArranging() {
        guard !arranging else { return }
        collapse()
        withAnimation(.snappy) { arranging = true }
    }

    private func endArranging() {
        guard arranging else { return }
        withAnimation(.snappy) {
            arranging = false
            draft = nil
        }
    }

    /// A tap on a jiggling card: the set in the Tallies editor, by the
    /// route the ＋ surfaces take — on both the iPhone and the iPad that is
    /// the Tallies sheet, pushed straight to the set's detail.
    private func edit(_ set: TagSet) {
        endArranging()
        model.pendingTagSetSelection = set.id
        openAppSection(.tagSets)
    }

    /// One step earlier or later in the shared order: the VoiceOver path
    /// to rearrange, where a drag is not available.
    private func move(_ set: TagSet, by offset: Int) {
        var sets = model.tagSets
        guard let index = sets.firstIndex(where: { $0.id == set.id }),
              sets.indices.contains(index + offset) else { return }
        sets.swapAt(index, index + offset)
        withAnimation(.snappy) { model.tagSets = sets }
    }

    /// The blank timer, or — while arranging — the Done that ends the
    /// mode, in the same thumb-reach slot.
    @ViewBuilder
    private var bottomButton: some View {
        if arranging {
            Button {
                endArranging()
            } label: {
                Label(String(localized: .commonDone), systemImage: "checkmark")
                    .frame(maxWidth: .infinity, minHeight: 32)
            }
            .buttonStyle(.borderedProminent)
            .buttonBorderShape(.capsule)
        } else {
            blankTimerButton
        }
    }

    /// Every start from a card or its chips (#255): close the panel and
    /// start. A start whose marks leave a value blank (`issue:`) shows its
    /// running row with the bare chip, and a tap on that row opens the
    /// editor sheet to fill the value in (#395). With the setting on, the
    /// sheet opens at once, at its medium detent and with no field
    /// focused: a keyboard raised with it covered the running row before
    /// the person saw it. The Mac popover still focuses the field; it has
    /// room to show the row and the form together.
    private func start(_ labels: [SpanLabel]) async {
        collapse()
        guard let created = await model.start(tags: labels) else { return }
        starts += 1
        if model.opensEditorOnValuelessStart,
           labels.contains(where: { $0.value.isEmpty }) {
            sheetSpanID = created.id
            await model.beginEditing(created)
        }
    }

    // MARK: Running

    @ViewBuilder
    private var runningSection: some View {
        if !model.activeTimers.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text(.commonRunning)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                ForEach(model.activeTimers) { timer in
                    runningRow(timer)
                }
            }
        }
    }

    /// Ad-hoc start with no marks — capture time first, classify in the
    /// editor while the clock runs. The created span opens straight into
    /// the editor, same as the Mac popover's blank-timer row.
    private var blankTimerButton: some View {
        Button {
            Task {
                if let created = await model.start(tags: []) {
                    starts += 1
                    sheetSpanID = created.id
                    await model.beginEditing(created)
                }
            }
        } label: {
            Label {
                Text(.launcherStartBlankTimer)
            } icon: {
                Image(systemName: "circle.dashed")
                    .foregroundStyle(.tint)
            }
            .frame(maxWidth: .infinity, minHeight: 32)
            .padding(.vertical, 6)
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        // Neutral text, as the tab bar under it: a tinted label over the
        // blue and cyan cards behind the glass did not read.
        .foregroundStyle(.primary)
        // The tab bar's glass: it lets the cards show through and darkens
        // or lightens with them, so the label reads over any card.
        .floatingGlass(interactive: true)
        .disabled(model.isBusy)
    }

    /// One running timespan: elapsed + marks, tap anywhere to edit, with an
    /// always-visible stop button — the popover folds stop/edit into
    /// hover-revealed icons; touch gets standing controls (#124).
    private func runningRow(_ timer: TimeSpan) -> some View {
        HStack(spacing: 12) {
            Button {
                sheetSpanID = timer.id
                Task { await model.beginEditing(timer) }
            } label: {
                VStack(alignment: .leading, spacing: 6) {
                    Text(model.elapsedString(since: timer.start))
                        .font(.title3.monospacedDigit())
                    if timer.labels.isEmpty {
                        Text(.commonNoMarks)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        FlowLayout(spacing: 4) {
                            ForEach(timer.labels, id: \.self) { tag in
                                TagPill(key: tag.key, value: tag.value,
                                        color: model.tagColor(for: tag.key,
                                                              value: tag.value))
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Button {
                stops += 1
                Task { await model.stop(id: timer.id) }
            } label: {
                Image(systemName: "stop.fill")
                    .font(.system(size: 18))
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(.bordered)
            .clipShape(Circle())
            .disabled(model.isBusy)
            .accessibilityLabel(String(localized: .commonStop))
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12).fill(.fill.tertiary))
    }

    // MARK: Quick start

    private func quickStartSection(columns: Int, columnStride: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(.launcherQuickStart)
                Spacer()
                if arranging {
                    Text(.launcherDragToMoveTap)
                        .transition(.opacity)
                }
            }
            .font(.subheadline)
            .foregroundStyle(.secondary)
            if model.tagSets.isEmpty {
                ContentUnavailableView {
                    Label(String(localized: .launcherNoTalliesYet), systemImage: "square.grid.2x2")
                } description: {
                    Text(.launcherATallyIsA)
                } actions: {
                    Button(String(localized: .launcherCreateATally)) {
                        model.newTagSet()
                        openAppSection(.tagSets)
                    }
                    .buttonStyle(.borderedProminent)
                }
            } else {
                // One Layout over one ForEach keeps every card's identity
                // through an arrange-mode reshuffle, so the frames animate.
                // An open card moves nothing: its quick marks float over
                // the grid (#299).
                let sets = draft ?? model.tagSets
                LauncherRowLayout(columns: columns, spacing: Self.spacing) {
                    ForEach(sets) { set in
                        card(set, columns: columns, columnStride: columnStride)
                    }
                }
                .overlayPreferenceValue(LauncherCardBounds.self) { bounds in
                    GeometryReader { proxy in
                        // A ForEach of at most one, not an `if`: each
                        // tally's panel is its own view, so when a tap on
                        // another card moves the open state, this one
                        // leaves as that one lifts.
                        ForEach(sets.filter { $0.id == expandedID }) { set in
                            if let anchor = bounds[set.id],
                               let index = sets.firstIndex(where: { $0.id == set.id }) {
                                quickMarkPanel(set, card: proxy[anchor],
                                               index: index, columns: columns)
                            }
                        }
                    }
                }
            }
        }
    }

    /// The open card's quick marks (#299), on glass over the two slots the
    /// card and one neighbor hold, and past them by `QuickMarkPanel.outset`
    /// on every side: the glass overflows the cards into the gutter. `card`
    /// is the tapped card's frame in the grid: the panel takes its row and
    /// its height from it, grows taller when the chips wrap, and lifts off
    /// it as it arrives. The content keeps the card's own inset, so the
    /// name sits where it would on the card. A tap on the
    /// panel off a chip closes it, as a tap anywhere else on the surface
    /// does.
    private func quickMarkPanel(_ set: TagSet, card: CGRect,
                                index: Int, columns: Int) -> some View {
        let outset = QuickMarkPanel.outset
        let frame = LauncherRowLayout.panelFrame(card: card, index: index,
                                                 columns: columns,
                                                 spacing: Self.spacing)
            .insetBy(dx: -outset, dy: -outset)
        let name = set.name.isEmpty ? "Untitled" : set.name
        return TagSetQuickMarks(set: set) { await start($0) }
            .padding(.horizontal, outset)
            .frame(width: frame.width)
            .frame(minHeight: frame.height)
            .contentShape(.rect(cornerRadius: QuickMarkPanel.radius))
            .onTapGesture { dismissPanel() }
            // The panel is a small modal: VoiceOver stays on its chips
            // until one starts or the escape gesture closes it.
            .accessibilityElement(children: .contain)
            .accessibilityLabel(String(localized: .launcherQuickMarks(name)))
            .accessibilityAddTraits(.isModal)
            .accessibilityAction(.escape) { dismissPanel() }
            // The transition places the panel as well as lifting it: see
            // `QuickMarkLift.position`.
            .transition(QuickMarkLift(
                position: frame.origin,
                origin: card.offsetBy(dx: -frame.minX, dy: -frame.minY)))
    }

    /// One card of the grid. Outside arrange mode it is the plain card,
    /// plus the long press that starts the mode. In arrange mode a
    /// transparent button covers the card, so a tap edits — never starts,
    /// stops or expands — and a drag moves the card through the shared
    /// order.
    private func card(_ set: TagSet, columns: Int, columnStride: CGFloat) -> some View {
        let name = set.name.isEmpty ? "Untitled" : set.name
        return TagSetCard(set: set, reordering: draft != nil, expansion: CardExpansion(
            expand: {
                panelFlips += 1
                withAnimation(Self.lift) { expandedID = set.id }
            },
            start: { await start($0) }))
            .anchorPreference(key: LauncherCardBounds.self, value: .bounds) {
                [set.id: $0]
            }
            .accessibilityHidden(arranging)
            .overlay {
                if arranging {
                    Button {
                        edit(set)
                    } label: {
                        Color.clear
                            .contentShape(RoundedRectangle(cornerRadius: 10))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(String(localized: .launcherEdit(name)))
                }
            }
            .accessibilityActions {
                Button(String(localized: .launcherEdit(name))) { edit(set) }
                Button(String(localized: .launcherMoveEarlier)) { move(set, by: -1) }
                Button(String(localized: .launcherMoveLater)) { move(set, by: 1) }
            }
            .modifier(Jiggle(active: arranging, seed: set.id))
            .modifier(CardReorderGesture(
                id: set.id, draft: $draft,
                committed: { model.tagSets },
                commit: { model.tagSets = $0 },
                columns: columns,
                columnStride: columnStride,
                rowStride: Self.rowStride,
                isEnabled: arranging))
            // High priority, or the card's button takes the touch on
            // release and starts or expands instead. A short tap fails the
            // press and still reaches the button.
            .highPriorityGesture(LongPressGesture(minimumDuration: 0.4)
                .onEnded { _ in beginArranging() })
    }
}

/// The arrange-mode wiggle (#289): a small rotation, about ±1.5°, three
/// and a half times a second, each card at its own phase so the grid does
/// not rock as one block. A paused timeline costs nothing outside the
/// mode. Reduce Motion keeps the cards still; the Done button and the
/// header hint still show the mode.
private struct Jiggle: ViewModifier {
    var active: Bool
    var seed: UUID
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let moving = active && !reduceMotion
        TimelineView(.animation(paused: !moving)) { context in
            content.rotationEffect(.degrees(moving ? angle(at: context.date) : 0))
        }
    }

    private func angle(at date: Date) -> Double {
        let phase = Double(seed.uuid.0) / 255 * 2 * .pi
        return 1.5 * sin(date.timeIntervalSinceReferenceDate * 2 * .pi * 3.5 + phase)
    }
}

/// The touch launcher's card grid (#255): `columns` equal-width slots per
/// row, in reading order. Rows take their tallest card, so a card that
/// grows (a large text size) takes its neighbors with it rather than
/// leaving a ragged row. No card changes its slot when one opens: the
/// quick-mark panel floats over the grid, in the frame `panelFrame` gives.
struct LauncherRowLayout: Layout {
    var columns: Int
    var spacing: CGFloat

    /// The two slots the quick-mark panel covers for the card at `index`,
    /// whose frame in the grid is `card`: two slots wide (one in a one-column
    /// grid), in the card's row. It opens out from under the thumb: a card
    /// in the left half takes the slot to its right, one in the right half
    /// the slot to its left.
    static func panelFrame(card: CGRect, index: Int, columns: Int,
                           spacing: CGFloat) -> CGRect {
        let columns = max(1, columns)
        let span = min(2, columns)
        let column = index % columns
        let rightHalf = column * 2 > columns - 1
        let first = rightHalf ? max(0, column - (span - 1))
                              : min(column, columns - span)
        return CGRect(x: card.minX + CGFloat(first - column) * (card.width + spacing),
                      y: card.minY,
                      width: card.width * CGFloat(span) + spacing * CGFloat(span - 1),
                      height: card.height)
    }

    /// Lay the subviews into frames for `width`, returning them and the
    /// total height.
    private func slots(width: CGFloat, subviews: Subviews) -> ([CGRect], CGFloat) {
        let columns = max(1, columns)
        let slotWidth = (width - spacing * CGFloat(columns - 1)) / CGFloat(columns)
        var frames: [CGRect] = []
        var y: CGFloat = 0
        for rowStart in stride(from: 0, to: subviews.count, by: columns) {
            let row = rowStart..<min(rowStart + columns, subviews.count)
            let height = row.map {
                subviews[$0].sizeThatFits(
                    ProposedViewSize(width: slotWidth, height: nil)).height
            }.max() ?? 0
            for index in row {
                frames.append(CGRect(x: CGFloat(index - rowStart) * (slotWidth + spacing),
                                     y: y, width: slotWidth, height: height))
            }
            y += height + spacing
        }
        return (frames, max(0, y - spacing))
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.replacingUnspecifiedDimensions().width
        let (_, height) = slots(width: width, subviews: subviews)
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let (frames, _) = slots(width: bounds.width, subviews: subviews)
        for (index, frame) in frames.enumerated() {
            subviews[index].place(at: CGPoint(x: bounds.minX + frame.minX,
                                              y: bounds.minY + frame.minY),
                                  proposal: ProposedViewSize(frame.size))
        }
    }
}

/// The iPhone home (#124): `LauncherSurface` under a navigation title, with
/// the section routes in a trailing menu — the compact-width counterpart of
/// the iPad split root's buttons-below-the-launcher (#126).
package struct IOSLauncherHome: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openAppSection) private var openAppSection

    package init() {}

    package var body: some View {
        NavigationStack {
            LauncherSurface()
                .navigationTitle(String(localized: .commonMomentTally))
                // One title, in the bar: the script wordmark when the fonts
                // are injected, else the plain inline title — never a large
                // title stacked under the wordmark.
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    // Palm Springs when the build carries the injected fonts —
                    // same degrade-to-system rule as everywhere else.
                    if let script = Brand.script(26) {
                        ToolbarItem(placement: .principal) {
                            Text(.commonMomentTally).font(script)
                        }
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Menu {
                            Button {
                                openAppSection(.tagSets)
                            } label: {
                                Label(String(localized: .launcherTallies), systemImage: "square.grid.2x2")
                            }
                            Button {
                                openAppSection(.review)
                            } label: {
                                Label(String(localized: .commonMarks), systemImage: "pencil.line")
                            }
                            Button {
                                openAppSection(.help)
                            } label: {
                                Label(String(localized: .commonHelp), systemImage: "questionmark.circle")
                            }
                            Button {
                                openAppSection(.settings)
                            } label: {
                                Label(String(localized: .commonSettings), systemImage: "gear")
                            }
                        } label: {
                            Label(String(localized: .launcherMore), systemImage: "ellipsis.circle")
                        }
                    }
                }
        }
    }
}
#endif

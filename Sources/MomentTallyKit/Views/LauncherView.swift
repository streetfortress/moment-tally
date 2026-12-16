import SwiftUI
import MomentTallyCore

/// The Mac's "see everything" surface complementing the popover's capped
/// Quick start list (#7), in the main window's Launcher tab: what is
/// running, then every tally as a card in a grid, then the ＋ card. It is
/// the iOS launcher's `LauncherSurface` for a window and a pointer — the
/// same running rows, the same cards, the same quick-mark panel over the
/// same grid — minus what only touch needs (arrange mode, the floating
/// blank-timer button, sheets).
///
/// A running timer is a row above the grid: elapsed time and its marks, a
/// click to open the Log's running editor under it in place, a stop
/// square. Clicking a card without quick marks starts it; a card with
/// quick marks opens its panel instead (#376), floated over the card and
/// its neighbor on glass (#299), and a chip there starts. A running card
/// stops its timer. A click anywhere off a card closes the open panel.
/// Dragging a card reorders the sets (#178) — there is deliberately no
/// launcher-only order: this is the one shared order, the same the Tallies
/// sidebar edits and the popover's first-N cap reads.
///
/// The reorder is a plain `DragGesture`, like the popover editor's
/// `GestureReorderGrip`, not `onDrag`/`onDrop`: a system drag session in this
/// grid flakily fails to conclude when the drop lands on the card that
/// started it — which the live reshuffle makes the common case, since the
/// dragged card parks under the cursor — and the stranded session then eats
/// the next click (verified 2026-08-05 on macbook-air). The gesture keeps
/// the same live-reshuffle feel with no session to strand. The columns are
/// computed from the width (rather than `.adaptive`) so the gesture can turn
/// cursor travel into a grid slot.
package struct LauncherView: View {
    @Environment(AppModel.self) private var model
    /// Mid-drag display order: the reshuffle animates through this draft
    /// only, so the model — and its per-mutation persist + the other
    /// surfaces reading the shared order — is written once, on drop.
    @State private var draft: [TagSet]?
    /// The card whose quick marks are open (#376) — grid state, since the
    /// grid floats the panel over that card and its neighbor (#299).
    @State private var expandedID: TagSet.ID?
    /// The running timer whose editor is open under its row. The editor
    /// binds the one shared `SpanEditSession`, so an edit typed here is the
    /// edit the popover and the Log show (#61).
    @State private var editingID: TimeSpan.ID?

    private static let minCardWidth: CGFloat = 140
    private static let spacing: CGFloat = 12
    private static let padding: CGFloat = 16
    /// One grid slot's vertical stride: the cards' `minHeight` 96 (their
    /// one-line content stays under it) plus the grid spacing.
    private static let rowStride: CGFloat = 96 + spacing
    /// The quick-mark panel's lift (#299): slow enough to see the glass
    /// stretch, with the bounce that carries it a little past its frame.
    private static let lift: Animation = .spring(duration: 0.5, bounce: 0.25)
    /// And its way back: shorter, no bounce. A close is not the event.
    private static let settle: Animation = .smooth(duration: 0.3)

    package init() {}

    package var body: some View {
        GeometryReader { geo in
            let content = geo.size.width - Self.padding * 2
            let columns = max(1, Int((content + Self.spacing)
                                     / (Self.minCardWidth + Self.spacing)))
            let cardWidth = (content - Self.spacing * CGFloat(columns - 1))
                            / CGFloat(columns)
            ScrollView {
                VStack(alignment: .leading, spacing: Self.spacing) {
                    runningSection
                    grid(columns: columns, columnStride: cardWidth + Self.spacing)
                    if let error = model.errorMessage {
                        Text(error)
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                }
                .padding(Self.padding)
                // At least the pane's height, so the empty space under a
                // short grid is part of the surface: a click there closes
                // the open panel too. Cards' and rows' own buttons win
                // over this.
                .frame(maxWidth: .infinity, minHeight: geo.size.height,
                       alignment: .top)
                .contentShape(Rectangle())
                .onTapGesture { collapse() }
            }
        }
        // A drag folds the open panel: the reshuffle moves the card it sat
        // on, and the glass would stay behind over the wrong slot.
        .onChange(of: draft != nil) { _, dragging in
            if dragging { collapse() }
        }
    }

    private func collapse() {
        guard expandedID != nil else { return }
        withAnimation(Self.settle) { expandedID = nil }
    }

    /// Every start from a card or its chips: close the panel and start. A
    /// start that leaves a mark's value blank (`issue:`) is the
    /// fill-in-the-value-per-start workflow (#149), so the new running
    /// row's editor opens at once, as the popover's does.
    private func start(_ labels: [SpanLabel]) async {
        collapse()
        guard let created = await model.start(tags: labels) else { return }
        if labels.contains(where: { $0.value.isEmpty }) {
            editingID = created.id
            await model.beginEditing(created)
        }
    }

    // MARK: Running

    @ViewBuilder
    private var runningSection: some View {
        if !model.activeTimers.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text(.launcherRunning)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                ForEach(model.activeTimers) { timer in
                    runningRow(timer)
                }
            }
        }
    }

    /// One running timespan, the iOS launcher's row at a pointer's scale:
    /// elapsed and marks, a click anywhere on them to open or close the
    /// editor under the row, and a stop square at the trailing end. The
    /// editor is the Log's (`TimeSpanEditorView`), which claims the shared
    /// session on the click and commits it when the row folds. A stop with
    /// the editor open commits the drafts first (#70): stopping must not
    /// discard an open edit. The row leaves with the timer — the launcher
    /// lists what runs — so a stop from the editor's own badge folds it
    /// rather than switching to the finished editor as the Log does.
    private func runningRow(_ timer: TimeSpan) -> some View {
        let editing = editingID == timer.id
        return VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Button {
                    if editing {
                        editingID = nil
                    } else {
                        editingID = timer.id
                        Task { await model.beginEditing(timer) }
                    }
                } label: {
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Text(model.elapsedString(since: timer.start))
                            .font(.title3.monospacedDigit())
                        if timer.labels.isEmpty {
                            Text(.launcherNoMarks)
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
                        Spacer(minLength: 0)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(String(localized: .launcherEditMarksAndNote))

                Button {
                    Task {
                        if model.editSession?.spanID == timer.id {
                            guard await model.commitEditSession() else { return }
                        }
                        await model.stop(id: timer.id)
                    }
                } label: {
                    Image(systemName: "stop.fill")
                        .font(.system(size: 16))
                }
                .buttonStyle(HoverIconButtonStyle())
                .disabled(model.isBusy)
                .help(String(localized: .launcherStop))
                .accessibilityLabel(String(localized: .launcherStop))
            }
            .padding(12)
            if editing {
                Divider()
                TimeSpanEditorView(span: timer,
                                   onDone: { editingID = nil },
                                   onOpen: { editingID = $0.id })
            }
        }
        .background(RoundedRectangle(cornerRadius: 12).fill(.fill.tertiary))
    }

    // MARK: Quick start

    /// The card grid, with the ＋ card last. The trailing ＋ card doubles as
    /// the empty state: with no sets saved, the grid is just the invitation
    /// to create one. The open card's panel floats over the grid from the
    /// card's measured bounds, as on iOS; the cards themselves never move
    /// when one opens.
    private func grid(columns: Int, columnStride: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(.launcherQuickStart)
                .font(.subheadline)
                .foregroundStyle(.secondary)
            cards(columns: columns, columnStride: columnStride)
        }
    }

    private func cards(columns: Int, columnStride: CGFloat) -> some View {
        let sets = draft ?? model.tagSets
        return LauncherRowLayout(columns: columns, spacing: Self.spacing) {
            ForEach(sets) { set in
                // The whole card is the drag handle — unlike the editor
                // rows there's no text selection to protect, and a click
                // without movement still lands as a click.
                TagSetCard(set: set, expansion: CardExpansion(
                    expand: { withAnimation(Self.lift) { expandedID = set.id } },
                    start: { await start($0) }))
                    .anchorPreference(key: LauncherCardBounds.self, value: .bounds) {
                        [set.id: $0]
                    }
                    .modifier(CardReorderGesture(
                        id: set.id, draft: $draft,
                        committed: { model.tagSets },
                        commit: { model.tagSets = $0 },
                        columns: columns,
                        columnStride: columnStride,
                        rowStride: Self.rowStride))
            }
            NewTagSetCard()
        }
        .overlayPreferenceValue(LauncherCardBounds.self) { bounds in
            GeometryReader { proxy in
                // A ForEach of at most one, not an `if`: each tally's panel
                // is its own view, so when a click on another card moves
                // the open state, this one leaves as that one lifts.
                ForEach(sets.filter { $0.id == expandedID }) { set in
                    if let anchor = bounds[set.id],
                       let index = sets.firstIndex(where: { $0.id == set.id }) {
                        LauncherQuickMarkPanel(set: set, card: proxy[anchor],
                                               index: index, columns: columns,
                                               spacing: Self.spacing,
                                               start: { await start($0) },
                                               dismiss: collapse)
                    }
                }
            }
        }
    }
}

/// The 2D counterpart of `GestureReorderGrip`: cursor travel in slot-stride
/// units picks the target grid slot (columns sideways, rows of `columns`
/// vertically), and the dragged card snaps there with a springy reshuffle.
/// The origin index is captured at gesture start, so the target is always
/// start + travel, immune to the reshuffles the gesture itself causes. The
/// gesture works on the shared `draft`, seeded from the committed order on
/// first movement and handed back through `commit` on release.
///
/// The iOS launcher reuses it in its arrange mode (#289) — the one mode in
/// which a drag on a card means "move" rather than "scroll" — and passes
/// `isEnabled` false outside it.
package struct CardReorderGesture: ViewModifier {
    let id: UUID
    @Binding var draft: [TagSet]?
    let committed: () -> [TagSet]
    let commit: ([TagSet]) -> Void
    let columns: Int
    let columnStride: CGFloat
    let rowStride: CGFloat
    var isEnabled = true
    @State private var startIndex: Int?

    package init(id: UUID, draft: Binding<[TagSet]?>,
                 committed: @escaping () -> [TagSet],
                 commit: @escaping ([TagSet]) -> Void,
                 columns: Int, columnStride: CGFloat, rowStride: CGFloat,
                 isEnabled: Bool = true) {
        self.id = id
        self._draft = draft
        self.committed = committed
        self.commit = commit
        self.columns = columns
        self.columnStride = columnStride
        self.rowStride = rowStride
        self.isEnabled = isEnabled
    }

    package func body(content: Content) -> some View {
        // High priority so travel claims the events from the card's button;
        // minimumDistance keeps stationary clicks reaching it. Global
        // coordinates, deliberately: the reshuffle moves the card under the
        // cursor, and a local-space translation would shrink by every slot
        // the card itself travels. Disabled, the mask leaves the card's own
        // gestures (its button, a scroll) alone.
        content.highPriorityGesture(
            DragGesture(minimumDistance: 5, coordinateSpace: .global)
                .onChanged { value in
                    if startIndex == nil {
                        draft = committed()
                        startIndex = draft?.firstIndex { $0.id == id }
                    }
                    guard var rows = draft, let start = startIndex else { return }
                    let target = slot(for: value.translation, from: start,
                                      in: rows.count)
                    if rows.firstIndex(where: { $0.id == id }) != target {
                        _ = rows.moveRow(id, onto: rows[target].id)
                        withAnimation(.snappy(extraBounce: 0.15)) {
                            draft = rows
                        }
                    }
                }
                .onEnded { value in
                    defer { startIndex = nil }
                    guard var rows = draft, let start = startIndex else { return }
                    // Apply the release point too, not just the last
                    // onChanged — a fast tail of the event stream can outrun
                    // the updates, and the drop belongs where the cursor let
                    // go. A no-op when the reshuffle already put it there.
                    let target = slot(for: value.translation, from: start,
                                      in: rows.count)
                    _ = rows.moveRow(id, onto: rows[target].id)
                    withAnimation(.snappy(extraBounce: 0.15)) {
                        commit(rows)
                        draft = nil
                    }
                },
            including: isEnabled ? .all : .subviews)
    }

    /// Cursor travel → grid slot: whole column-strides sideways plus whole
    /// row-strides of `columns` vertically, clamped to the array.
    private func slot(for translation: CGSize, from start: Int, in count: Int) -> Int {
        let dx = Int((translation.width / columnStride).rounded())
        let dy = Int((translation.height / rowStride).rounded())
        return max(0, min(count - 1, start + dx + dy * columns))
    }
}

/// The trailing "create" tile, last in both launchers' grids (#385): dashed
/// outline, no fill, so it reads as an action rather than a set. Opens the
/// Tallies editor on a fresh set — the settings-window tab on the Mac, the
/// Tallies sheet on iOS — by the `openAppSection` seam.
package struct NewTagSetCard: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openAppSection) private var openAppSection
    @State private var hovering = false

    package init() {}

    package var body: some View {
        Button {
            model.newTagSet()
            openAppSection(.tagSets)
        } label: {
            VStack(spacing: 8) {
                Image(systemName: "plus")
                    .font(.system(size: 28))
                Text(.commonNewTally)
                    .font(.headline)
            }
            .frame(maxWidth: .infinity, minHeight: 96)
            .foregroundStyle(hovering ? AnyShapeStyle(.primary) : AnyShapeStyle(.secondary))
            .background(
                RoundedRectangle(cornerRadius: 10)
                    .strokeBorder(.secondary.opacity(hovering ? 0.7 : 0.4),
                                  style: StrokeStyle(lineWidth: 1.5, dash: [6, 4]))
            )
            .contentShape(RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(String(localized: .launcherCreateATally))
    }
}

/// How a launcher grid opens a card's quick marks (#255, #299, #376): the
/// grid owns which card is open and floats the quick-mark panel over it;
/// the card only asks to open, and routes its plain start. Both launchers
/// pass one; only the Tallies editor's inert preview card has none.
package struct CardExpansion {
    package var expand: () -> Void
    /// The card's plain start goes through here, as the panel's chips do,
    /// so the grid can close the panel and hand off in one place.
    package var start: ([SpanLabel]) async -> Void

    package init(expand: @escaping () -> Void,
                 start: @escaping ([SpanLabel]) async -> Void) {
        self.expand = expand
        self.start = start
    }
}

/// One launcher card: the set's icon and name on a tile tinted with the first
/// tag's color (the set's own fallback color when it has no tags — the
/// quick-labels-only case — and accent when that isn't picked either).
///
/// The card keeps one face on every platform (#376). A tap or click on a
/// card with quick marks asks the grid for its panel (via `expansion`):
/// the grid floats `TagSetQuickMarks` over the card on glass (#299), and a
/// chip there starts — the chips are that card's only starts. A card
/// without quick marks starts on the one tap, alongside any running
/// timers (overlapping timespans are supported). A set that is itself
/// running shows a stop square instead, and the tap stops that timer: the
/// square stands on touch, and comes up on hover under a pointer, where
/// the card otherwise dims. The hover-revealed chips the Mac had before
/// #376 are gone: one gesture, one meaning, on both platforms.
package struct TagSetCard: View {
    @Environment(AppModel.self) private var model
    package let set: TagSet
    /// The Tallies editor embeds the card as a live preview (#179): the
    /// hover feedback stays, but clicks are inert and the running/busy
    /// states don't leak in.
    package var isPreview = false
    /// The grid's open-the-quick-marks seam; nil only in the preview.
    package var expansion: CardExpansion?
    @State private var hovering = false
    /// Counts the taps that stop this card's timer — the trigger for the
    /// stop haptic (#352). Starts get theirs from the grid's start funnel.
    @State private var stopTaps = 0

    package init(set: TagSet, isPreview: Bool = false,
                 expansion: CardExpansion? = nil) {
        self.set = set
        self.isPreview = isPreview
        self.expansion = expansion
    }

    /// Touch platforms get standing affordances where the Mac uses hover
    /// (#124): the running card's stop scrim stays on.
    private static var touchIdioms: Bool {
        #if os(iOS)
        true
        #else
        false
        #endif
    }

    private var tint: Color { model.cardTint(for: set) }

    private var isRunning: Bool { !isPreview && model.isRunning(set) }
    private var busy: Bool { !isPreview && model.isBusy }
    private var opensPanel: Bool {
        expansion != nil && !model.quickLabels(for: set).isEmpty
    }

    package var body: some View {
        Button {
            tapped()
        } label: {
            VStack(spacing: 8) {
                TagSetIcon(set: set, size: 28)
                Text(set.name.isEmpty ? "Untitled" : set.name)
                    .font(.headline)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, minHeight: 96)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(busy)
        .foregroundStyle(tint.contrastingTextColor)
        .background(RoundedRectangle(cornerRadius: 10).fill(tint))
        .overlay {
            if isRunning && (hovering || Self.touchIdioms) {
                RoundedRectangle(cornerRadius: 10)
                    .fill(.black.opacity(0.35))
                    .allowsHitTesting(false)
                Image(systemName: "stop.fill")
                    .font(.system(size: 28))
                    .foregroundStyle(.white)
                    .allowsHitTesting(false)
            }
        }
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .strokeBorder(.white.opacity(hovering && !busy ? 0.6 : 0),
                              lineWidth: 2)
        )
        .opacity(busy || (isRunning && !hovering && !Self.touchIdioms) ? 0.5 : 1)
        .onHover { hovering = $0 }
        .sensoryFeedback(.stop, trigger: stopTaps)
        .help(helpText)
    }

    /// The tap (#255, #376): a running card stops; a startable card with
    /// quick labels and a grid that can open them asks the grid for its
    /// panel instead of starting — the chips there are its only starts;
    /// the rest start plain.
    private func tapped() {
        guard !isPreview else { return }
        if let running = model.runningTimer(for: set) {
            stopTaps += 1
            Task { await model.stop(id: running.id) }
            return
        }
        if let expansion {
            if opensPanel {
                expansion.expand()
            } else {
                Task { await expansion.start(set.labels) }
            }
        } else {
            Task { await model.start(tagSet: set) }
        }
    }

    /// The pointer's tooltip: what the click will do.
    private var helpText: String {
        if isRunning {
            return String(localized: .launcherStopTheRunningTimer)
        }
        if opensPanel {
            return String(localized: .launcherShowQuickMarks)
        }
        if set.labels.isEmpty {
            return String(localized: .launcherStartWithNoMarks)
        }
        return String(localized: .commonStartWith(set.labels.map {
            $0.value.isEmpty ? $0.key : "\($0.key): \($0.value)"
        }.joined(separator: ", ")))
    }
}

/// What an open card shows (#255, #299): the tally's identity — icon
/// beside the name, its own marks under it, valueless marks as bare keys —
/// then the quick-mark chips as full-size targets. This is the onboarding
/// concept card's anatomy: what one tap starts, then what a chip adds to
/// it. It draws no background of its own: the launchers float it over the
/// grid on `quickMarkGlass`, and the Tallies editor previews it the same
/// way.
package struct TagSetQuickMarks: View {
    @Environment(AppModel.self) private var model
    package let set: TagSet
    /// Every chip's start. The editor's preview passes a no-op.
    package var start: ([SpanLabel]) async -> Void

    package init(set: TagSet, start: @escaping ([SpanLabel]) async -> Void) {
        self.set = set
        self.start = start
    }

    package var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                TagSetIcon(set: set, size: 24)
                    .frame(width: 30)
                VStack(alignment: .leading, spacing: 4) {
                    Text(set.name.isEmpty ? "Untitled" : set.name)
                        .font(.headline)
                        .lineLimit(1)
                    if !set.labels.isEmpty {
                        FlowLayout(spacing: 4) {
                            ForEach(set.labels, id: \.self) { tag in
                                // The card takes its color from the first
                                // mark, and the glass over it shows that
                                // color: the pill would melt into the
                                // panel without an edge of its own.
                                TagPill(key: tag.key, value: tag.value,
                                        color: model.tagColor(for: tag.key,
                                                              value: tag.value))
                                    .overlay(Capsule()
                                        .strokeBorder(.white.opacity(0.7),
                                                      lineWidth: 1))
                            }
                        }
                    }
                }
                Spacer(minLength: 0)
            }
            .accessibilityElement(children: .combine)
            FlowLayout(spacing: 6) {
                ForEach(model.quickLabels(for: set)) { quick in
                    QuickLabelChip(set: set, quick: quick, filled: true,
                                   start: start)
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        // The label color itself, not the hierarchical `.primary`: the
        // editor shows this in a section header, and `.primary` there is
        // the header's grey. The glass is light in light mode and dark in
        // dark mode, so the label color reads on it in both.
        .foregroundStyle(Color.primary)
    }
}

/// A launcher card in miniature — the same icon on the same flat tile at
/// row scale, so the popover's quick-start rows read as the same objects as
/// the Launcher grid's cards (#201).
package struct LauncherTileIcon: View {
    @Environment(AppModel.self) private var model
    package let set: TagSet
    package var size: CGFloat = 22

    package init(set: TagSet, size: CGFloat = 22) {
        self.set = set
        self.size = size
    }

    package var body: some View {
        let tint = model.cardTint(for: set)
        TagSetIcon(set: set, size: size * 0.5, weight: .medium)
            .foregroundStyle(tint.contrastingTextColor)
            .frame(width: size, height: size)
            .background(RoundedRectangle(cornerRadius: size * 0.27).fill(tint))
    }
}

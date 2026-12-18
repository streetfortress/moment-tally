import SwiftUI
#if os(macOS)
import AppKit
#endif
import MomentTallyCore

/// The Calendar tab (#286): one component with three modes. **Week** is
/// the 7-column grid on a vertical time axis, moments as colored blocks
/// (like the web UI's calendar); **Day** gives one day the whole width, so
/// lanes and labels get room; **Month** is a vertical scroll of months,
/// each a grid of day cards filled with that day's tally colors (a pie
/// clipped to the card) with its total and the top set's icon (#304).
/// A time-scale zoom
/// (pinch, the −/+ buttons, ⌘−/⌘=; on iOS a glass row of −, Fit, + over
/// the grid) changes the points per hour of the week and day grids. A
/// zoom step holds the hour at the viewport's centre in place; a pinch
/// holds the hour under the fingers (#373). The grid shows the working
/// day — 07:00–22:00, widened to cover any span outside it — so the empty
/// night doesn't eat the canvas. The zoom has a
/// floor: the visible hours always fill the grid's viewport (#303), so a
/// portrait iPad or a tall window never ends in a blank band.
///
/// Short spans in sequence crowd a small scale: a block with text is a
/// line tall, so a 10-minute span covers the top of the next. Three or
/// more blocks whose drawn frames collide fold into their longest one or
/// two and a "+n" pill (`CalendarLayout.collisionClusters`); a tap on the
/// pill zooms until the run fills the viewport, and the run splits (#373).
///
/// Blocks carry the tally set's tile and the labels as chips on a
/// tinted surface. Overlapping spans cascade: the later one draws over
/// the earlier, indented, so both keep their width and time stays to
/// scale; tapping a
/// block jumps to the Log tab with that span open for editing (#130 — the
/// grid is too dense for a popover); a long-press / right-click shows the
/// block's details. Spans crossing midnight render one segment per day
/// they touch. Mode and zoom persist (`CalendarSetup`).
/// The hairline between day cells — NSColor.separatorColor / UIColor.separator.
private var separatorColor: Color {
    #if os(macOS)
    Color(nsColor: .separatorColor)
    #else
    Color(uiColor: .separator)
    #endif
}

package struct CalendarView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openAppSection) private var openAppSection
    /// A tapped block's editor: a sheet on iOS, the Log hand-off (#130)
    /// where the shell injects nothing.
    @Environment(\.editSpan) private var editSpan
    /// Inside a screen-long outer scroll (#280) the grid shows its whole
    /// height and the outer scroll moves through the day; there is no
    /// viewport of its own to anchor at 08:00.
    @Environment(\.outerScroll) private var outerScroll
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    #endif
    /// The hour height the current pinch started from.
    @State private var pinchBase: Double?
    /// Where the grid's scroll sits: its offset, and the hour at the top
    /// of the viewport, so a day ⇄ week switch opens the new grid where
    /// the old one was instead of at 08:00. A plain box, not view state:
    /// it changes on every scroll frame, and as state it rebuilt the whole
    /// calendar each time (the #346 lesson).
    @State private var scrollTrack = ScrollTrack()
    /// OS 17 only: set when a pinch ends, the hour to put back at the top
    /// (without `ScrollPosition` the pinch cannot hold its focus live).
    @State private var pinchAnchor: Double?
    /// The hour a change of scale holds in place, and how far below the
    /// viewport's top it sits (#340, #373): the hour under the fingers for
    /// a pinch, the centre of a run for its pill. Nil for a zoom step,
    /// which holds the hour at the viewport's centre.
    @State private var zoomAnchor: ZoomAnchor?
    /// Where the grid's `ScrollPosition` should go next (OS 18,
    /// `GridScroll`): each scale change sets one.
    @State private var scrollRequest: GridScrollRequest?
    /// A zoom from a button or a pill, running (`animateZoom`).
    @State private var zoomTask: Task<Void, Never>?
    /// The grid's viewport height (#303): the visible hours stretch to fill
    /// it when the zoom alone would leave the page short — a working day
    /// at 40pt/h is 600pt, and a portrait iPad has 1000 to give.
    @State private var viewportHeight: CGFloat = 0
    /// Month mode (#304): the section under the top of the month scroll,
    /// and the ends of the range of months on screen once the scroll or
    /// the stepping widened it.
    @State private var scrolledMonth: Date?
    @State private var monthRangeFirst: Date?
    @State private var monthRangeLast: Date?
    /// The month sections near the viewport (their cards are drawn), and
    /// those whose top has passed the viewport's top edge. Each slot
    /// reports only when it crosses one of those lines (#346): a section's
    /// raw top changes every scroll frame, and as view state it rebuilt
    /// the whole calendar on every frame — the month scroll's stutter.
    @State private var nearMonths: Set<Date> = []
    @State private var passedMonths: Set<Date> = []
    /// The area below the month view's weekday headers, which size the
    /// headers to the grid's columns (#365). It changes only on a resize.
    @State private var monthArea: CGSize = .zero
    /// False until the initial scroll to the calendar month has landed.
    @State private var monthScrollSettled = false

    private let gutterWidth: CGFloat = 46

    package init() {}

    private var isCompact: Bool {
        #if os(iOS)
        horizontalSizeClass == .compact
        #else
        false
        #endif
    }

    private var setup: CalendarSetup { model.history.calendarSetup }
    /// The points per hour that fill the viewport with the visible hours —
    /// the zoom's floor. Zero until the viewport is known (or when there is
    /// none: the outer-scroll embedding lays the grid out at its zoom).
    private var fillHourHeight: Double {
        guard viewportHeight > 0 else { return 0 }
        return Double(viewportHeight) / Double(max(1, visibleHours.count))
    }
    /// The effective scale: the zoom, or the fill floor when that's taller
    /// (#303) — so the grid always reaches the bottom of its viewport and
    /// zooming in past the fill still grows it through the scroll.
    private var hourHeight: CGFloat { CGFloat(max(setup.hourHeight, fillHourHeight)) }

    package var body: some View {
        @Bindable var history = model.history
        VStack(spacing: 0) {
            header
            Divider()

            switch setup.mode {
            case .week:
                dayHeaderRow(days: history.days, tappable: true)
                Divider()
                timeGrid(days: history.days)
            case .day:
                dayHeaderRow(days: [history.dayInterval], tappable: false)
                Divider()
                timeGrid(days: [history.dayInterval])
            case .month:
                monthScroll
            }

            if let error = history.errorMessage {
                Divider()
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .lineLimit(2)
                    .padding(6)
            }
        }
        .task { await history.loadIfNeeded() }
        .onChange(of: setup.mode) { _, mode in
            if mode == .month { history.alignMonthToDisplayedDay() }
        }
        #if os(iOS)
        // A phone has no room for the Mac's control row: refresh sits in
        // the navigation bar (a pull refreshes too), and the zoom is the
        // glass row over the grid.
        .toolbar {
            if isCompact {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(String(localized: .commonRefresh), systemImage: "arrow.clockwise") {
                        Task { await refresh() }
                    }
                }
            }
        }
        #endif
    }

    /// Reload whatever the mode shows.
    private func refresh() async {
        if setup.mode == .month { await model.history.reloadMonth() }
        else { await model.history.reload() }
    }

    // MARK: Header

    /// The Calendar's own row, the History tabs' one shape (#163): the mode
    /// picker leads, then the stepping cluster and the window's label; the
    /// trailing side carries the zoom (the Mac's; iOS zooms from the glass
    /// row), progress and refresh.
    /// Compact widths (the phone) take two rows: the picker across the
    /// width, then the window's label leading and `‹ Today ›` trailing —
    /// refresh moves to the toolbar.
    private var header: some View {
        Group {
            if isCompact {
                VStack(spacing: 6) {
                    modePicker
                    HStack(spacing: 4) {
                        windowLabel
                        if model.history.isLoading || model.history.isLoadingMonth {
                            ProgressView().controlSize(.small)
                        }
                        Spacer(minLength: 4)
                        steppingCluster
                    }
                }
            } else {
                HStack(spacing: 8) {
                    modePicker
                    steppingCluster
                    windowLabel
                    Spacer()
                    trailingCluster
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    private var modePicker: some View {
        @Bindable var history = model.history
        return Picker(String(localized: .calendarView), selection: $history.calendarSetup.mode) {
            ForEach(CalendarMode.allCases) { mode in
                Text(mode.label).tag(mode)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .fixedSize(horizontal: !isCompact, vertical: false)
    }

    /// `‹ Today ›`, stepping by the mode's unit.
    private var steppingCluster: some View {
        let history = model.history
        return HStack(spacing: 2) {
            Button {
                switch setup.mode {
                case .day: history.goToPreviousDay()
                case .week: history.goToPreviousWeek()
                case .month: history.goToPreviousMonth()
                }
            } label: {
                Image(systemName: "chevron.left")
            }
            .accessibilityLabel(String(localized: .calendarPrevious))
            Button(String(localized: .commonToday)) { history.goToToday() }
                .disabled(isOnToday)
            Button {
                switch setup.mode {
                case .day: history.goToNextDay()
                case .week: history.goToNextWeek()
                case .month: history.goToNextMonth()
                }
            } label: {
                Image(systemName: "chevron.right")
            }
            .accessibilityLabel(String(localized: .calendarNext))
        }
    }

    private var isOnToday: Bool {
        switch setup.mode {
        case .day: model.history.isToday
        case .week: model.history.isCurrentWeek
        case .month: model.history.isCurrentMonth
        }
    }

    private var windowLabel: some View {
        let history = model.history
        let text = switch setup.mode {
        case .day: history.dayLabel
        case .week: history.weekLabel
        case .month: history.monthLabel
        }
        return Text(text)
            .font(isCompact ? .title3.bold() : .headline)
            .lineLimit(1)
            .minimumScaleFactor(0.75)
    }

    /// Nothing to zoom out to once the grid is at its fill floor: a
    /// smaller zoom would draw the same grid. Fit has nothing to do there
    /// either.
    private var atFillFloor: Bool {
        setup.hourHeight <= max(CalendarSetup.hourHeightRange.lowerBound, fillHourHeight)
    }

    private var atMaxZoom: Bool {
        setup.hourHeight >= CalendarSetup.hourHeightRange.upperBound
    }

    @ViewBuilder
    private var trailingCluster: some View {
        let history = model.history
        #if os(macOS)
        if setup.mode != .month {
            HStack(spacing: 2) {
                Button { zoom(by: 1 / 1.25) } label: {
                    Image(systemName: "minus.magnifyingglass")
                }
                .keyboardShortcut("-", modifiers: .command)
                .disabled(atFillFloor)
                .accessibilityLabel(String(localized: .calendarZoomOut2))
                .help(String(localized: .calendarZoomOut3))
                Button { zoom(by: 1.25) } label: {
                    Image(systemName: "plus.magnifyingglass")
                }
                .keyboardShortcut("=", modifiers: .command)
                .disabled(atMaxZoom)
                .accessibilityLabel(String(localized: .calendarZoomIn2))
                .help(String(localized: .calendarZoomIn3))
            }
        }
        #endif
        if history.isLoading || history.isLoadingMonth {
            ProgressView().controlSize(.small)
        }
        Button {
            Task { await refresh() }
        } label: {
            Image(systemName: "arrow.clockwise")
        }
        .help(String(localized: .commonRefresh))
    }

    /// Steps from the effective scale, not the stored zoom: with the grid
    /// at its fill floor, the first zoom-in should grow it, not spend a
    /// step catching the stored value up.
    private func zoom(by factor: Double) {
        animateZoom(to: Double(hourHeight) * factor)
    }

    /// Back to the scale where the visible hours fill the viewport — the
    /// fill floor (#303).
    private func fit() {
        animateZoom(to: fillHourHeight)
    }

    /// A run's pill (#373): zoom until the run fills most of the viewport,
    /// and at least until its blocks separate, with its middle at the
    /// viewport's centre.
    private func zoom(into pill: ClusterPill) {
        let hours = max(1 / 60, pill.end - pill.start)
        let fill = Double(viewportHeight) * 0.8 / hours
        animateZoom(to: max(fill, pill.splitHourHeight * 1.05),
                    anchor: ZoomAnchor(hour: (pill.start + pill.end) / 2, screenY: viewportHeight / 2))
    }

    /// A zoom from a button or a pill, as a quick run of anchored steps —
    /// what a pinch does under the fingers. A `withAnimation` would grow
    /// the content while the scroll view still clamps to the old height,
    /// so the anchor could not hold. Without an `anchor` the hour at the
    /// viewport's centre holds. OS 17 cannot follow the steps: it jumps.
    private func animateZoom(to target: Double, anchor: ZoomAnchor? = nil) {
        zoomTask?.cancel()
        let from = Double(hourHeight)
        let to = max(min(target, CalendarSetup.hourHeightRange.upperBound),
                     max(CalendarSetup.hourHeightRange.lowerBound, fillHourHeight))
        let lower = Double(visibleHours.lowerBound)
        let held = anchor ?? ZoomAnchor(hour: lower + Double((scrollTrack.offset + viewportHeight / 2) / hourHeight),
                                        screenY: viewportHeight / 2)
        guard abs(to - from) > 0.5 else {
            // Already at that scale (a pill at the zoom's ceiling): only
            // the scroll moves.
            zoomTask = nil
            if anchor != nil { scroll(toY: CGFloat(held.hour - lower) * hourHeight - held.screenY) }
            return
        }
        zoomAnchor = held
        guard GridScroll.isAvailable, outerScroll == nil else {
            // OS 17 jumps: the rescale that follows takes the anchor. An
            // embedded grid has no scroll of its own to anchor.
            setHourHeight(to)
            if outerScroll != nil { zoomAnchor = nil }
            return
        }
        zoomTask = Task { @MainActor in
            let frames = 16
            for frame in 1...frames {
                try? await Task.sleep(for: .milliseconds(16))
                guard !Task.isCancelled else { return }
                // Ease out, and scale geometrically, so each step of the
                // zoom reads the same at any magnification.
                let t = 1 - pow(1 - Double(frame) / Double(frames), 3)
                setHourHeight(from * pow(to / from, t))
            }
            zoomAnchor = nil
            zoomTask = nil
        }
    }

    #if os(iOS)
    /// The iOS zoom (#373): −, Fit, + as glass buttons over the grid's
    /// foot, in thumb reach above the tab bar — the launcher's blank-timer
    /// row, for the Calendar. A hardware keyboard gets the Mac's ⌘− / ⌘=.
    private var zoomRow: some View {
        HStack(spacing: 10) {
            Button(String(localized: .calendarZoomOut), systemImage: "minus") { zoom(by: 1 / 1.25) }
                .labelStyle(.iconOnly)
                .keyboardShortcut("-", modifiers: .command)
                .disabled(atFillFloor)
                .modifier(ZoomGlassButton(shape: .circle))
            Button { fit() } label: {
                Text(.calendarFit).frame(minWidth: 40)
            }
            .disabled(atFillFloor)
            .accessibilityHint(Text(.calendarFitHint))
            .modifier(ZoomGlassButton(shape: .capsule))
            Button(String(localized: .calendarZoomIn), systemImage: "plus") { zoom(by: 1.25) }
                .labelStyle(.iconOnly)
                .keyboardShortcut("=", modifiers: .command)
                .disabled(atMaxZoom)
                .modifier(ZoomGlassButton(shape: .circle))
        }
        .font(.body.weight(.semibold))
        .controlSize(.large)
        .modifier(ZoomGlassGroup())
    }
    #endif

    private func setHourHeight(_ value: Double) {
        let clamped = min(max(value, CalendarSetup.hourHeightRange.lowerBound),
                          CalendarSetup.hourHeightRange.upperBound)
        model.history.calendarSetup.hourHeight = clamped
    }

    // MARK: Day headers

    /// "Tue 22 · 2h 25m" per column; in week mode a tap opens the day, in
    /// day mode (the day already open) it opens the Log on the day (#298),
    /// and a visible Log button at the header's trailing edge says so —
    /// seven week columns have no room for one, so week → day → Log is
    /// the path there. Either way the context menu offers the Log.
    private func dayHeaderRow(days: [DateInterval], tappable: Bool) -> some View {
        HStack(spacing: 0) {
            Color.clear.frame(width: gutterWidth, height: 1)
            ForEach(days, id: \.start) { day in
                let isToday = day.contains(Date())
                let seconds = model.history.totalSeconds(in: day)
                // An empty day shows no total: "0s" under every future
                // day read as data. The blank keeps the row's height.
                // One line: "8hr 45min" overflows a phone's 50pt column,
                // and a wrapped total pushed the row's height around.
                let total = Text(seconds > 0 ? CalendarLayout.durationLabel(seconds) : " ")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                let label = Group {
                    if isCompact && tappable {
                        // The phone's week: seven 50pt columns, so the
                        // weekday and the date stack, the date the size
                        // a thumb aims at, today a filled disc.
                        VStack(spacing: 2) {
                            Text(day.start.formatted(.dateTime.weekday(.abbreviated)).uppercased())
                                .font(.caption2.weight(isToday ? .semibold : .medium))
                                .foregroundStyle(isToday ? Color.accentColor : .secondary)
                            Text(day.start.formatted(.dateTime.day()))
                                .font(.body.weight(isToday ? .bold : .medium))
                                .monospacedDigit()
                                .foregroundStyle(isToday ? Color.white : .primary)
                                .frame(width: 28, height: 28)
                                .background {
                                    if isToday { Circle().fill(Color.accentColor) }
                                }
                            total
                        }
                    } else {
                        VStack(spacing: 1) {
                            Text(day.start.formatted(.dateTime.weekday(.abbreviated).day()))
                                .font(.caption.weight(isToday ? .bold : .regular))
                                .foregroundStyle(isToday ? Color.accentColor : .primary)
                            total
                        }
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 3)
                .contentShape(Rectangle())
                .accessibilityElement(children: .combine)
                Button {
                    if tappable {
                        model.history.showDay(day.start, switchingMode: true)
                    } else {
                        showInLog(day)
                    }
                } label: {
                    label
                }
                .buttonStyle(.plain)
                .help(tappable ? String(localized: .calendarShowThisDay) : String(localized: .calendarShowThisDayIn))
                .contextMenu {
                    Button(String(localized: .commonShowInLog), systemImage: "list.bullet.rectangle") {
                        showInLog(day)
                    }
                }
                .overlay(alignment: .trailing) {
                    if !tappable {
                        Button {
                            showInLog(day)
                        } label: {
                            Label(String(localized: .commonShowInLog), systemImage: "list.bullet.rectangle")
                                .font(.caption)
                        }
                        .buttonStyle(.borderless)
                        .padding(.trailing, 8)
                        .help(String(localized: .calendarShowThisDaysMoments))
                    }
                }
            }
        }
    }

    /// Hand a day to the Log (#298): its rows under a "Tue 22" chip, the
    /// week moved over first when the day is outside the loaded one (a
    /// month card can be).
    /// A block's tap: the shell's editor when it injects one (the iOS
    /// sheet), else the #130 hand-off — the Log scrolls to the row and
    /// expands it.
    private func edit(_ span: TimeSpan) {
        if let editSpan {
            editSpan(span)
        } else {
            model.history.requestLog(editing: span)
            openAppSection(.log)
        }
    }

    private func showInLog(_ day: DateInterval) {
        model.history.requestLog(filter: LogFilter(window: day))
        openAppSection(.log)
    }

    // MARK: Time grid (week + day)

    private var visibleHours: Range<Int> {
        CalendarLayout.visibleHours(days: setup.mode == .day ? [model.history.dayInterval] : model.history.days,
                                    spans: model.history.spans)
    }

    private var gridHeight: CGFloat { hourHeight * CGFloat(visibleHours.count) }

    @ViewBuilder
    private func timeGrid(days: [DateInterval]) -> some View {
        let hours = visibleHours
        let grid = HStack(alignment: .top, spacing: 0) {
            hourGutter(hours: hours)
            ForEach(days, id: \.start) { day in
                dayColumn(day, hours: hours)
            }
        }
        .frame(height: gridHeight)
        // The whole grid takes the pinch (#373): without a shape, the empty
        // grid had no hit area, and a pinch only started on a block or a
        // line — the hardest place to start one in a dense area.
        .contentShape(Rectangle())
        // Pinch (touch, or a trackpad on the Mac) scales the hour height
        // from where the gesture started; the buttons step it.
        .gesture(
            MagnifyGesture()
                .onChanged { value in
                    if pinchBase == nil {
                        zoomTask?.cancel()
                        zoomTask = nil
                        // The gesture's locations are in the grid's space.
                        zoomAnchor = ZoomAnchor(hour: Double(hours.lowerBound) + Double(value.startLocation.y / hourHeight),
                                                screenY: value.startLocation.y - scrollTrack.offset)
                    }
                    let base = pinchBase ?? Double(hourHeight)
                    pinchBase = base
                    setHourHeight(base * value.magnification)
                }
                .onEnded { _ in
                    if pinchBase != nil, !GridScroll.isAvailable, let focus = zoomAnchor {
                        // Without the live scroll (OS 17) the grid grew
                        // from its top; put the focus back now.
                        pinchAnchor = focus.hour - Double(focus.screenY - Self.labelClearance) / Double(hourHeight)
                    }
                    pinchBase = nil
                    zoomAnchor = nil
                }
        )

        if outerScroll != nil {
            grid
        } else {
            GeometryReader { viewport in
                ScrollViewReader { proxy in
                    ScrollView {
                        grid
                            .background {
                                GeometryReader { content in
                                    Color.clear.preference(
                                        key: ScrollOffsetKey.self,
                                        value: -content.frame(in: .named("calendarScroll")).minY)
                                }
                            }
                    }
                    .coordinateSpace(name: "calendarScroll")
                    // Open where the last grid was (a day ⇄ week switch
                    // builds a new one), 08:00 the first time. OS 17 keeps
                    // 08:00: its anchor also governs size changes.
                    .gridScroll(request: scrollRequest,
                                initialAnchor: anchor(forHour: GridScroll.isAvailable ? scrollTrack.topHour : 8,
                                                      viewportHeight: viewport.size.height, hours: hours),
                                onOffset: { track(offset: $0, hours: hours) })
                    #if os(iOS)
                    .refreshable { await refresh() }
                    .safeAreaInset(edge: .bottom) {
                        zoomRow
                            .padding(.bottom, 8)
                    }
                    #endif
                    // The fill floor follows the viewport: a window resize
                    // or a rotation re-stretches the grid.
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
                        viewportHeight = height
                    }
                    .onPreferenceChange(ScrollOffsetKey.self) { offset in
                        // OS 17 only: on 18 this preference stopped
                        // following the scroll (it read 0 wherever the
                        // grid sat — the root of #373's jump to the top),
                        // and `GridScroll` reports the offset instead.
                        if !GridScroll.isAvailable { track(offset: offset, hours: hours) }
                    }
                    // Every change of scale — a zoom step, Fit, a pinch
                    // tick, a pill, a rotation's new fill floor — holds
                    // one hour in place (#373): the anchor's, else the one
                    // at the viewport's centre. The offset read here is
                    // still the old layout's.
                    .onChange(of: hourHeight) { old, new in
                        rescale(from: old, to: new, hours: hours, proxy: proxy,
                                viewportHeight: viewport.size.height)
                    }
                    .onChange(of: pinchAnchor) { _, anchor in
                        if let anchor {
                            keepTopHour(proxy, anchor, viewportHeight: viewport.size.height)
                            pinchAnchor = nil
                        }
                    }
                }
            }
        }
    }

    private func track(offset: CGFloat, hours: Range<Int>) {
        scrollTrack.offset = offset
        scrollTrack.topHour = Double(hours.lowerBound) + Double(offset + Self.labelClearance) / hourHeight
    }

    /// Scroll so the anchor's hour sits where it sat before the scale went
    /// from `old` to `new`. A step or Fit has no anchor: the hour at the
    /// viewport's centre stays at the centre.
    private func rescale(from old: CGFloat, to new: CGFloat, hours: Range<Int>,
                         proxy: ScrollViewProxy, viewportHeight: CGFloat) {
        guard old > 0, new > 0, old != new else { return }
        // OS 17 cannot follow a pinch tick by tick; its end re-anchors.
        if pinchBase != nil, !GridScroll.isAvailable { return }
        // A pinch or a running zoom keeps its anchor for the next step.
        let continuing = pinchBase != nil || zoomTask != nil
        let lower = Double(hours.lowerBound)
        let anchor = zoomAnchor
            ?? ZoomAnchor(hour: lower + Double((scrollTrack.offset + viewportHeight / 2) / old),
                          screenY: viewportHeight / 2)
        let y = max(0, CGFloat(anchor.hour - lower) * new - anchor.screenY)
        if !continuing { zoomAnchor = nil }
        if GridScroll.isAvailable {
            scroll(toY: y)
        } else {
            keepTopHour(proxy, lower + Double((y + Self.labelClearance) / new), viewportHeight: viewportHeight)
        }
    }

    /// OS 18: send the grid's `ScrollPosition` to `y`, after the update
    /// that lays out a new height — in this one the content is still the
    /// old size, and the scroll would stop at the old bottom.
    private func scroll(toY y: CGFloat) {
        scrollRequest = GridScrollRequest(y: max(0, y), serial: (scrollRequest?.serial ?? 0) + 1)
    }

    /// OS 17: scroll so `hour` sits at the top again (to the quarter hour),
    /// once the new layout has settled — a beat later, since the scroll
    /// view lays out its new content after this update commits.
    private func keepTopHour(_ proxy: ScrollViewProxy, _ hour: Double, viewportHeight: CGFloat) {
        let target = hour
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            let hours = visibleHours
            let quarter = Int(((target - Double(hours.lowerBound)) * 4).rounded())
            let clamped = min(max(quarter, 0), hours.count * 4 - 1)
            // Align the cell's top the label clearance below the viewport's
            // top: a UnitPoint anchor aligns the same fraction of both, so
            // fraction × (viewport − cell) = clearance.
            let cell = hourHeight / 4
            let fraction = Self.labelClearance / max(1, viewportHeight - cell)
            proxy.scrollTo(Self.quarterMarkerID(clamped), anchor: UnitPoint(x: 0, y: fraction))
        }
    }

    /// The narrowest lane a block writes text in; below it, colour and
    /// symbol only. "11:00 – 13:00" at the week's 9pt beside a tile needs
    /// about 80 — an iPad's overlap lane at 68 wrapped it to shreds.
    private static let textLaneWidth: CGFloat = 80
    /// How far each level of an overlap cascade steps in.
    private static let cascadeIndent: CGFloat = 24
    /// Below this a block lays out as one line (tile, time, chips).
    private static let oneLineHeight: CGFloat = 40
    /// From this height a block wraps its chips instead of fading them:
    /// room for the time and two rows of chips.
    private static let wrapChipsHeight: CGFloat = 60

    /// A block's marks as chips on one line: whole when they fit, else
    /// clipped at the block's edge under a short fade — never wrapped or
    /// swapped for plain text, which read as the note.
    @ViewBuilder
    private func chipRow(_ span: TimeSpan, fontSize: CGFloat) -> some View {
        if !span.labels.isEmpty {
            let chips = HStack(spacing: 3) {
                ForEach(span.labels, id: \.self) { label in
                    BlockChip(label: label, fontSize: fontSize,
                              color: model.tagColor(for: label.key, value: label.value))
                }
            }
            .fixedSize()
            ViewThatFits(in: .horizontal) {
                chips
                // minWidth 0: without it the frame reports the chips'
                // full width and the block overflows its lane.
                chips
                    .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
                    .clipped()
                    .mask {
                        HStack(spacing: 0) {
                            Rectangle()
                            LinearGradient(colors: [.black, .clear],
                                           startPoint: .leading, endPoint: .trailing)
                                .frame(width: 18)
                        }
                    }
            }
        }
    }

    private static func quarterMarkerID(_ quarter: Int) -> String { "quarter-\(quarter)" }

    private struct ScrollOffsetKey: PreferenceKey {
        static let defaultValue: CGFloat = 0
        static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
    }

    /// From these zooms the grid draws quarter-hour lines, then labels
    /// them in the gutter.
    private static let quarterLinesHourHeight: CGFloat = 120
    private static let quarterLabelsHourHeight: CGFloat = 240

    /// Points above an hour line the viewport's top edge sits, so the
    /// hour's label isn't clipped by the edge.
    private static let labelClearance: CGFloat = 8

    /// The UnitPoint whose aligned scroll offset puts `hour` at the top:
    /// offset = fraction × (content − viewport).
    private func anchor(forHour hour: Double, viewportHeight: CGFloat, hours: Range<Int>) -> UnitPoint {
        let scrollable = gridHeight - viewportHeight
        guard scrollable > 0 else { return .top }
        let offset = max(0, CGFloat(hour - Double(hours.lowerBound)) * hourHeight - Self.labelClearance)
        return UnitPoint(x: 0, y: min(1, offset / scrollable))
    }

    private func hourGutter(hours: Range<Int>) -> some View {
        ZStack(alignment: .topTrailing) {
            Color.clear
            // Labels on the hour lines; the window's first hour is the top
            // edge and goes unlabelled.
            ForEach(Array(hours.dropFirst()), id: \.self) { hour in
                Text(String(format: "%02d:00", hour))
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .padding(.trailing, 4)
                    .padding(.top, CGFloat(hour - hours.lowerBound) * hourHeight - 6)
            }
            if hourHeight >= Self.quarterLabelsHourHeight {
                ForEach(0..<(hours.count * 4), id: \.self) { quarter in
                    if !quarter.isMultiple(of: 4) {
                        Text(String(format: ":%02d", (quarter % 4) * 15))
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.tertiary)
                            .padding(.trailing, 4)
                            .padding(.top, CGFloat(quarter) * hourHeight / 4 - 6)
                    }
                }
            }
        }
        .frame(width: gutterWidth, height: gridHeight)
        // Invisible quarter-hour cells `keepTopHour` scrolls to. A stack,
        // not padded views: padding would put every cell's layout frame at
        // the top, and scrollTo aligns the frame.
        .overlay(alignment: .top) {
            VStack(spacing: 0) {
                ForEach(0..<(hours.count * 4), id: \.self) { quarter in
                    Color.clear
                        .frame(height: hourHeight / 4)
                        .id(Self.quarterMarkerID(quarter))
                }
            }
        }
    }

    /// Vertical position of a moment within the visible hours.
    private func y(of date: Date, in day: DateInterval, hours: Range<Int>) -> CGFloat {
        let hoursIn = date.timeIntervalSince(day.start) / 3600 - Double(hours.lowerBound)
        return CGFloat(hoursIn) * hourHeight
    }

    private func dayColumn(_ day: DateInterval, hours: Range<Int>) -> some View {
        GeometryReader { geo in
            ZStack(alignment: .topLeading) {
                // Hour lines + left border.
                ForEach(Array(hours), id: \.self) { hour in
                    Rectangle()
                        .fill(separatorColor.opacity(0.5))
                        .frame(height: 1)
                        .padding(.top, CGFloat(hour - hours.lowerBound) * hourHeight)
                }
                // Zoomed in far enough that an hour is a screenful (#340),
                // faint quarter-hour lines keep short spans readable.
                if hourHeight >= Self.quarterLinesHourHeight {
                    ForEach(0..<(hours.count * 4), id: \.self) { quarter in
                        if !quarter.isMultiple(of: 4) {
                            Rectangle()
                                .fill(separatorColor.opacity(0.2))
                                .frame(height: 1)
                                .padding(.top, CGFloat(quarter) * hourHeight / 4)
                        }
                    }
                }
                Rectangle()
                    .fill(separatorColor)
                    .frame(width: 1)

                let layout = blockLayout(for: day, hours: hours, columnWidth: geo.size.width)
                ZStack(alignment: .topLeading) {
                    ForEach(layout.segments) { segment in
                        block(segment, day: day, hours: hours, columnWidth: geo.size.width)
                    }
                }
                ZStack(alignment: .topTrailing) {
                    Color.clear.allowsHitTesting(false)
                    ForEach(layout.pills) { pill in
                        clusterPill(pill)
                    }
                }

                // The present moment, in today's column: a hairline with
                // a dot at the gutter edge.
                let now = Date()
                if day.contains(now) {
                    let lineY = y(of: now, in: day, hours: hours)
                    if lineY >= 0, lineY <= gridHeight {
                        HStack(spacing: 0) {
                            Circle()
                                .fill(Color.red)
                                .frame(width: 6, height: 6)
                            Rectangle()
                                .fill(Color.red)
                                .frame(height: 1.5)
                        }
                        .padding(.top, lineY - 3)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: gridHeight)
    }

    /// The least height a block draws at: one line of text, or a sliver
    /// of colour in a lane too narrow for text.
    private static func minBlockHeight(narrow: Bool, single: Bool) -> CGFloat {
        narrow ? 9 : (single ? 17 : 14)
    }

    /// A run's "+n" pill (#373): the count of the blocks it folds, at the
    /// column's trailing edge where the first of them starts. A tap zooms
    /// in until they separate.
    private func clusterPill(_ pill: ClusterPill) -> some View {
        let single = setup.mode == .day
        return Button {
            zoom(into: pill)
        } label: {
            Text(verbatim: "+\(pill.count)")
                .font(.system(size: single ? 11 : 9, weight: .semibold).monospacedDigit())
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, single ? 7 : 4)
                .padding(.vertical, single ? 2 : 1)
                .foregroundStyle(.secondary)
                .background {
                    Capsule().fill(.background)
                    Capsule().fill(Color.secondary.opacity(0.16))
                }
                .overlay(Capsule().strokeBorder(Color.secondary.opacity(0.35), lineWidth: 0.5))
                // A thumb's target around a small capsule.
                .padding(6)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(.calendarMoreMoments(pill.count, pill.accessibilityRange)))
        .accessibilityHint(Text(.calendarMoreMomentsHint))
        .help(String(localized: .calendarMoreMomentsHelp(pill.count, pill.accessibilityRange)))
        .padding(.top, max(0, pill.top - 6))
        .padding(.trailing, single ? 2 : -4)
    }

    /// A block reads as the object the Launcher shows (#302): the matched
    /// tally set's tile (`LauncherTileIcon`) — or a placeholder tile in the
    /// first label's colour when no set claims the span — beside the time,
    /// then the labels as chips (`BlockChip`), always chips — on one line
    /// that fades out at the edge — and (day mode) the note in secondary
    /// text. A short span is one line: tile, time, chips. The surface is a
    /// light wash of the block colour (`BlockSurface`), so the chips carry
    /// the colour. A narrow lane is the wash and the tally's symbol.
    @ViewBuilder
    private func block(_ segment: CalendarSegment, day: DateInterval, hours: Range<Int>,
                       columnWidth: CGFloat) -> some View {
        let top = y(of: segment.interval.start, in: day, hours: hours)
        let single = setup.mode == .day
        // A cascaded block steps in from the column's leading edge by its
        // depth, so the edge of the one under it shows.
        let inner = columnWidth - 5
        let indent = min(Self.cascadeIndent, inner * 0.25)
        let x = 3 + CGFloat(segment.depth) * indent
        let blockWidth = inner - CGFloat(segment.depth) * indent
        let color = blockColor(segment.span)
        let fontSize: CGFloat = single ? 11 : 9
        let set = model.tagSet(for: segment.span)
        let tileSize: CGFloat = single ? 22 : 16
        // Below a text width (a phone's week column) any text wraps to
        // shreds; the block is its colour and the tally's symbol, and the
        // accessibility label carries the rest.
        let narrow = blockWidth < Self.textLaneWidth
        // A block with text is at least one line tall, so a short span
        // keeps its tile and length at any zoom; where that runs into the
        // next block, the next one draws over its foot.
        let height = max(Self.minBlockHeight(narrow: narrow, single: single),
                         CGFloat(segment.interval.duration / 3600) * hourHeight)
        // Under one text block's height the block is a single line: tile,
        // time, then the chips, fading out where they run past the edge.
        let oneLine = height < Self.oneLineHeight
        let showsTile = !narrow && (oneLine ? height >= 14 : height >= tileSize + 6)
        let rowTile = max(10, min(tileSize, height - 6))

        Button {
            edit(segment.span)
        } label: {
            Group {
                if narrow {
                    // Color.clear keeps a block with no symbol from
                    // collapsing to nothing — the surface needs a frame.
                    ZStack(alignment: .top) {
                        Color.clear
                        if let set, height >= 20, blockWidth >= 18 {
                            TagSetIcon(set: set, size: 11, weight: .semibold)
                                .foregroundStyle(color)
                                .padding(.top, 2)
                        }
                    }
                } else if oneLine {
                    HStack(spacing: 5) {
                        if showsTile {
                            blockTile(set: set, color: color, size: rowTile)
                        }
                        if height >= 12 {
                            Text(durationLabel(segment.span))
                                .font(.system(size: fontSize, weight: .semibold).monospacedDigit())
                                .fixedSize()
                        }
                        chipRow(segment.span, fontSize: fontSize)
                    }
                    .frame(maxHeight: .infinity)
                } else {
                    HStack(alignment: .top, spacing: 6) {
                        if showsTile {
                            blockTile(set: set, color: color, size: tileSize)
                        }
                        VStack(alignment: .leading, spacing: 3) {
                            Text(durationLabel(segment.span))
                                .font(.system(size: fontSize, weight: .semibold).monospacedDigit())
                                .lineLimit(1)   // "1hr 45min" must not break at its space
                            // A tall block has the rows to wrap its chips;
                            // the block's clip takes whatever still
                            // doesn't fit.
                            if height >= Self.wrapChipsHeight {
                                FlowLayout(spacing: 3) {
                                    ForEach(segment.span.labels, id: \.self) { label in
                                        BlockChip(label: label, fontSize: fontSize,
                                                  color: model.tagColor(for: label.key, value: label.value))
                                    }
                                }
                            } else {
                                chipRow(segment.span, fontSize: fontSize)
                            }
                            // The note is plain secondary text: the marks
                            // are always chips, so the two never read alike.
                            if single, height >= 62, !segment.span.note.isEmpty {
                                Text(segment.span.note)
                                    .font(.system(size: fontSize))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(2)
                            }
                        }
                    }
                }
            }
            .foregroundStyle(.primary)
            .padding(.vertical, oneLine ? 1 : 4)
            .padding(.leading, narrow ? 3 : 7)
            .padding(.trailing, 3)
            .frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .modifier(BlockSurface(color: color, running: segment.span.isRunning,
                                    raised: segment.depth > 0))
            .clipped()
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: "\(durationLabel(segment.span)), \(segment.span.timeRangeLabel), \(tagText(segment.span))"))
        .accessibilityHint(editSpan == nil ? String(localized: .calendarEditsTheMomentIn) : String(localized: .calendarEditsTheMoment))
        .frame(width: max(blockWidth - 1.5, 6), height: height)
        .padding(.leading, x)
        .padding(.top, top)
        .help(Text(verbatim: [
            "\(segment.span.timeRangeLabel)  \(tagText(segment.span))",
            segment.span.note.isEmpty ? nil : segment.span.note,
            editSpan == nil ? String(localized: .calendarClickToEditIn) : nil
        ].compactMap { $0 }.joined(separator: "\n")))
        // The tooltip's content on a right-click, with the Log hops. Mac
        // only: on touch a tap opens the moment sheet, and that is enough —
        // the long-press menu duplicated it. Jumping to a day in the Log
        // waits for the Log's own date picker (#316).
        #if os(macOS)
        .contextMenu {
            Text(segment.span.timeRangeLabel)
            Text(tagText(segment.span))
            if !segment.span.note.isEmpty {
                Text(segment.span.note)
            }
            Divider()
            Button(String(localized: .calendarEditInLog)) {
                model.history.requestLog(editing: segment.span)
                openAppSection(.log)
            }
            // The filtered hops (#298): the block's day, or every moment
            // carrying the block's marks — the "what else was this" question.
            Button(String(localized: .calendarShowDayInLog), systemImage: "calendar") {
                showInLog(day)
            }
            if !segment.span.labels.isEmpty {
                Button(String(localized: .calendarShowMomentsWithThese), systemImage: "tag") {
                    model.history.requestLog(filter: LogFilter(labels: segment.span.labels))
                    openAppSection(.log)
                }
            }
        }
        #endif
    }

    /// The set's launcher tile at block scale, or the placeholder: the
    /// same rounded square in the first label's colour with no glyph —
    /// the shape says "a tally", the colour says which.
    @ViewBuilder
    private func blockTile(set: TagSet?, color: Color, size: CGFloat) -> some View {
        if let set {
            LauncherTileIcon(set: set, size: size)
        } else {
            RoundedRectangle(cornerRadius: size * 0.27)
                .fill(color)
                .overlay(RoundedRectangle(cornerRadius: size * 0.27)
                    .strokeBorder(color.contrastingTextColor.opacity(0.35), lineWidth: 1))
                .frame(width: size, height: size)
        }
    }

    /// The whole span's length, not this day's slice of it — a block is
    /// the moment, wherever midnight cuts it. A running span counts to now.
    private func durationLabel(_ span: TimeSpan) -> String {
        CalendarLayout.durationLabel(span.durationSeconds)
    }

    private func tagText(_ span: TimeSpan) -> String {
        span.labels
            .map { $0.value.isEmpty ? $0.key : "\($0.key):\($0.value)" }
            .joined(separator: " ")
    }

    /// Blocks take the color of their first tag (the web UI similarly
    /// derives block color from tags).
    private func blockColor(_ span: TimeSpan) -> Color {
        color(for: span.labels.first)
    }

    private func color(for label: SpanLabel?) -> Color {
        if let label {
            return model.tagColor(for: label.key, value: label.value)
        }
        return .gray
    }

    // MARK: Month scroll

    /// Months as sections of day cards (`DayCard`, #304) in one vertical
    /// scroll, oldest at the top — scroll up for earlier months. Each
    /// month loads as its section nears the viewport; the section under
    /// the viewport's top reports back as `calendarMonth`, so the header's
    /// label follows the scroll, and the stepping / Today / a mode switch
    /// scroll to their month. Tap a card to open that day.
    ///
    /// Section heights are computed, not measured: every section is a
    /// placeholder of known height that draws its cards only near the
    /// viewport (a lazy stack estimates unrealised heights, and a scroll
    /// target across two years of estimates lands rows off). So the
    /// initial anchor is arithmetic, and `scrollTo` is exact.
    private var monthScroll: some View {
        VStack(spacing: 0) {
            // The headers sit over the columns: the same grid, from the
            // area measured below them (#365).
            let headerGrid = monthGrid(in: monthArea)
            HStack(spacing: headerGrid.gap) {
                ForEach(weekdayHeaders, id: \.self) { name in
                    Text(name)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .frame(width: headerGrid.side)
                        .padding(.vertical, 4)
                }
            }
            .frame(maxWidth: .infinity)
            Divider()
            if outerScroll != nil {
                // Embedded in a page scroll: the calendar month alone, its
                // cards no larger than 96pt.
                MonthSection(month: model.history.calendarMonth, grid: headerGrid, titled: false)
                    .onGeometryChange(for: CGSize.self) { $0.size } action: { monthArea = $0 }
            } else {
                GeometryReader { geo in
                    if #available(iOS 18.0, macOS 15.0, *) {
                        // ScrollPosition and one scroll-geometry reading in
                        // place of ScrollViewReader and a geometry reading
                        // per month: nothing re-runs per frame but the
                        // offset arithmetic.
                        PositionedMonthScroll(grid: monthGrid(in: geo.size),
                                              viewportHeight: geo.size.height)
                    } else {
                    let grid = monthGrid(in: geo.size)
                    let months = monthRange
                    // Computed here, not in the reader's content: that
                    // closure runs again on every scroll frame (its proxy
                    // follows the scroll targets), and these don't change
                    // with the scroll (#346).
                    let heights = months.map { Self.monthHeight($0, grid: grid) }
                    let anchor = Self.monthAnchor(for: model.history.calendarMonth, months: months,
                                             heights: heights, viewportHeight: geo.size.height)
                    ScrollViewReader { proxy in
                        ScrollView {
                            VStack(spacing: 0) {
                                Button {
                                    extendMonths(proxy)
                                } label: {
                                    Label(String(localized: .calendarEarlierMonths), systemImage: "chevron.up")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .frame(maxWidth: .infinity)
                                        .frame(height: Self.earlierRowHeight)
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                ForEach(Array(zip(months, heights)), id: \.0) { month, height in
                                    monthSlot(month, height: height, grid: grid,
                                              viewportHeight: geo.size.height)
                                        .id(month)
                                }
                            }
                        }
                        .coordinateSpace(name: "monthScroll")
                        #if os(iOS)
                        .refreshable { await refresh() }
                        #endif
                        .defaultScrollAnchor(anchor)
                        // Tracking starts once the first layout has
                        // landed on the anchor: an early report must not
                        // become the calendar month.
                        .task {
                            try? await Task.sleep(for: .milliseconds(100))
                            monthScrollSettled = true
                        }
                        .onChange(of: passedMonths) { _, passed in
                            guard monthScrollSettled,
                                  let current = passed.max() ?? months.first,
                                  current != scrolledMonth else { return }
                            scrolledMonth = current
                            model.history.setCalendarMonth(current)
                        }
                        .onChange(of: model.history.calendarMonth) { _, month in
                            // A step, Today, or a day → month switch: scroll
                            // there. A scroll-driven change is already there.
                            if month != scrolledMonth { showMonth(month, proxy, animated: true) }
                        }
                    }
                    }
                }
                .onGeometryChange(for: CGSize.self) { $0.size } action: { monthArea = $0 }
            }
        }
    }

    /// The month grid for the area below the weekday headers: the scroll's
    /// viewport, or, embedded in a page scroll, its width alone with the
    /// cards capped at 96pt.
    private func monthGrid(in area: CGSize) -> CalendarLayout.MonthGrid {
        outerScroll != nil
            ? CalendarLayout.MonthGrid(width: area.width, maxSide: 96)
            : CalendarLayout.MonthGrid(width: area.width, height: area.height)
    }

    /// The month sections on screen: the trailing two years through the
    /// month after the later of this month and the calendar month — one
    /// past, so the calendar month can sit at the top with a shorter
    /// section below it instead of the scroll clamping on its tail — and
    /// extended as the stepping or "Earlier months" reaches past either end.
    private var monthRange: [Date] {
        Self.monthRange(current: model.history.calendarMonth,
                        first: monthRangeFirst, last: monthRangeLast)
    }

    /// `monthRange` from its inputs, shared with `PositionedMonthScroll`.
    fileprivate static func monthRange(current: Date, first rangeFirst: Date?,
                                       last rangeLast: Date?) -> [Date] {
        let calendar = Calendar.current
        let thisMonth = calendar.dateInterval(of: .month, for: Date())?.start ?? Date()
        let after = calendar.date(byAdding: .month, value: 1, to: max(thisMonth, current)) ?? current
        let last = max(rangeLast ?? after, after)
        let first = min(rangeFirst
                        ?? calendar.date(byAdding: .month, value: -24, to: last) ?? last,
                        current)
        return CalendarLayout.months(from: first, through: last)
    }

    /// Twelve more months above the oldest, which stays where it is.
    private func extendMonths(_ proxy: ScrollViewProxy) {
        guard let first = monthRange.first else { return }
        monthRangeFirst = Calendar.current.date(byAdding: .month, value: -12, to: first)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            proxy.scrollTo(first, anchor: .top)
        }
    }

    /// Put `month` at the top, widening the range when it lies outside.
    /// A widened range lays out first; the scroll follows a beat later.
    private func showMonth(_ month: Date, _ proxy: ScrollViewProxy, animated: Bool = false) {
        var widened = false
        if let first = monthRange.first, month < first { monthRangeFirst = month; widened = true }
        if let last = monthRange.last, month >= last {
            monthRangeLast = Calendar.current.date(byAdding: .month, value: 1, to: month)
            widened = true
        }
        scrolledMonth = month
        let scroll = {
            if animated {
                withAnimation(.snappy) { proxy.scrollTo(month, anchor: .top) }
            } else {
                proxy.scrollTo(month, anchor: .top)
            }
        }
        if widened {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05, execute: scroll)
        } else {
            scroll()
        }
    }

    /// The initial scroll position with `month` at the top, as the
    /// fraction of the scrollable height its offset is (the time grid's
    /// `anchor(forHour:)` arithmetic).
    fileprivate static func monthAnchor(for month: Date, months: [Date], heights: [CGFloat],
                             viewportHeight: CGFloat) -> UnitPoint {
        var offset = Self.earlierRowHeight
        var content = Self.earlierRowHeight
        for (candidate, height) in zip(months, heights) {
            if candidate < month { offset += height }
            content += height
        }
        let scrollable = content - viewportHeight
        guard scrollable > 0 else { return .top }
        return UnitPoint(x: 0, y: min(1, offset / scrollable))
    }

    /// A section's height — what `MonthSection` lays out.
    fileprivate static func monthHeight(_ month: Date, grid: CalendarLayout.MonthGrid) -> CGFloat {
        grid.sectionHeight(rows: CalendarLayout.monthGridRows(month: month))
    }

    fileprivate static let earlierRowHeight: CGFloat = 32

    /// The calendar's weekday names in its first-weekday order.
    private var weekdayHeaders: [String] {
        let calendar = Calendar.current
        let symbols = calendar.shortWeekdaySymbols
        let first = calendar.firstWeekday - 1
        return (0..<7).map { symbols[(first + $0) % 7] }
    }

    /// A month's slot in the scroll: the computed height always, the
    /// cards only within a page of the viewport. Its top decides both the
    /// realisation and the tracking, but only the two crossings reach view
    /// state: the transform runs every frame, the action only on a change.
    /// The month under the top edge is the latest that has passed it, or
    /// the first month while the scroll sits above every section (the
    /// "Earlier months" row).
    private func monthSlot(_ month: Date, height: CGFloat, grid: CalendarLayout.MonthGrid,
                           viewportHeight: CGFloat) -> some View {
        MonthSlot(month: month, height: height, grid: grid, isNear: nearMonths.contains(month))
            .onGeometryChange(for: MonthSlotPlace.self) { proxy in
                let top = proxy.frame(in: .named("monthScroll")).minY
                return MonthSlotPlace(near: top < 2 * viewportHeight && top + height > -viewportHeight,
                                      passed: top <= 8)
            } action: { place in
                if place.near { nearMonths.insert(month) } else { nearMonths.remove(month) }
                if place.passed { passedMonths.insert(month) } else { passedMonths.remove(month) }
            }
    }

    // MARK: Segment layout (overlap cascade)

    /// This day's slice of every span, in drawing order — by start, the
    /// longer first on a tie.
    private func clippedSegments(for day: DateInterval) -> [(span: TimeSpan, interval: DateInterval)] {
        let now = Date()
        return model.history.spans
            .compactMap { span in
                let start = max(span.start, day.start)
                let end = min(span.end ?? now, day.end)
                guard end > start else { return nil }
                return (span, DateInterval(start: start, end: end))
            }
            .sorted {
                $0.1.start != $1.1.start ? $0.1.start < $1.1.start : $0.1.duration > $1.1.duration
            }
    }

    /// What a day column draws at the current scale (#373): the blocks
    /// outside any run of colliding frames, and each run's longest one or
    /// two (`CalendarLayout.collisionClusters`), each with its depth in the
    /// overlap cascade (`CalendarLayout.cascadeDepths`) — a block that
    /// starts while another runs draws over it, indented, instead of both
    /// halving their width. The rest of each run is a pill. The cascade
    /// counts only drawn blocks, so a folded one indents nothing.
    private func blockLayout(for day: DateInterval, hours: Range<Int>,
                             columnWidth: CGFloat) -> (segments: [CalendarSegment], pills: [ClusterPill]) {
        let clipped = clippedSegments(for: day)
        // The run test sizes blocks as the uncascaded lane draws them.
        let minHeight = Self.minBlockHeight(narrow: columnWidth - 5 < Self.textLaneWidth,
                                            single: setup.mode == .day)
        let extents = clipped.map {
            CalendarLayout.BlockExtent(start: $0.interval.start.timeIntervalSince(day.start) / 3600,
                                       end: $0.interval.end.timeIntervalSince(day.start) / 3600,
                                       minHeight: Double(minHeight))
        }
        let clusters = CalendarLayout.collisionClusters(extents, hourHeight: Double(hourHeight))
        var hidden = Set<Int>()
        var pills: [ClusterPill] = []
        for cluster in clusters where cluster.hidden.count > 0 {
            hidden.formUnion(cluster.hidden)
            let members = cluster.members.map { extents[$0] }
            let start = members.map(\.start).min() ?? 0
            let end = members.map(\.end).max() ?? start
            let first = clipped[cluster.hidden[0]]
            let runStart = clipped[cluster.members[0]].interval.start
            let runEnd = clipped[cluster.members.max { extents[$0].end < extents[$1].end } ?? 0].interval.end
            let range = (runStart..<runEnd).formatted(.interval.hour().minute())
            pills.append(ClusterPill(
                id: "\(first.span.id)-\(Int(first.interval.start.timeIntervalSince1970))",
                top: y(of: first.interval.start, in: day, hours: hours),
                count: cluster.hidden.count,
                start: start, end: end,
                splitHourHeight: CalendarLayout.splitHourHeight(extents, members: cluster.members),
                accessibilityRange: range))
        }
        let drawn = clipped.indices.filter { !hidden.contains($0) }.map { clipped[$0] }
        let depths = CalendarLayout.cascadeDepths(drawn.map(\.interval))
        let segments = zip(drawn, depths).map {
            CalendarSegment(span: $0.span, interval: $0.interval, depth: $1)
        }
        return (segments, pills)
    }
}

/// The month scroll on OS 18 (#346 follow-up). The fallback in
/// `CalendarView.monthScroll` re-runs its ScrollViewReader content on every
/// frame (the proxy follows the scroll targets) and reads every month
/// slot's geometry. Here the position is a `ScrollPosition`, and one
/// `onScrollGeometryChange` turns the offset into the window of months —
/// the ones near the viewport, and the one under its top edge — so state
/// changes only when that window does. Every month's height is arithmetic,
/// so a month's offset is too, and scrolling to it is `scrollTo(y:)`.
@available(iOS 18.0, macOS 15.0, *)
private struct PositionedMonthScroll: View {
    @Environment(AppModel.self) private var model
    let grid: CalendarLayout.MonthGrid
    let viewportHeight: CGFloat

    @State private var position = ScrollPosition()
    @State private var window = MonthWindow()
    @State private var rangeFirst: Date?
    @State private var rangeLast: Date?
    /// The month the scroll last put at the top, or reported there.
    @State private var scrolledMonth: Date?
    /// False until the initial scroll to the calendar month has landed.
    @State private var settled = false

    private var months: [Date] {
        CalendarView.monthRange(current: model.history.calendarMonth, first: rangeFirst, last: rangeLast)
    }

    var body: some View {
        let months = months
        let heights = months.map { CalendarView.monthHeight($0, grid: grid) }
        let tops = Self.tops(heights)
        ScrollView {
            VStack(spacing: 0) {
                Button {
                    extendMonths(months)
                } label: {
                    Label(String(localized: .calendarEarlierMonths), systemImage: "chevron.up")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                        .frame(height: CalendarView.earlierRowHeight)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                ForEach(Array(zip(months, heights)), id: \.0) { month, height in
                    MonthSlot(month: month, height: height, grid: grid,
                              isNear: window.near.contains(month))
                }
            }
        }
        .scrollPosition($position)
        #if os(iOS)
        .refreshable { await model.history.reloadMonth() }
        #endif
        .defaultScrollAnchor(CalendarView.monthAnchor(for: model.history.calendarMonth, months: months,
                                                      heights: heights, viewportHeight: viewportHeight))
        .onScrollGeometryChange(for: MonthWindow.self) { geometry in
            Self.window(top: geometry.contentOffset.y, viewportHeight: geometry.containerSize.height,
                        months: months, tops: tops, heights: heights)
        } action: { _, new in
            window = new
            guard settled, let current = new.current, current != scrolledMonth else { return }
            scrolledMonth = current
            model.history.setCalendarMonth(current)
        }
        // Tracking starts once the first layout has landed on the anchor:
        // an early report must not become the calendar month.
        .task {
            try? await Task.sleep(for: .milliseconds(100))
            settled = true
        }
        .onChange(of: model.history.calendarMonth) { _, month in
            // A step, Today, or a day → month switch: scroll there. A
            // scroll-driven change is already there.
            if month != scrolledMonth { showMonth(month, animated: true) }
        }
    }

    /// Each month's top in the scroll content, below the "Earlier months" row.
    private static func tops(_ heights: [CGFloat]) -> [CGFloat] {
        var top = CalendarView.earlierRowHeight
        return heights.map { height in
            defer { top += height }
            return top
        }
    }

    /// The months within a page of the viewport, and the month whose
    /// section holds its top edge: the latest whose top has passed it, or
    /// the first month while the scroll sits above every section. The same
    /// lines the fallback's per-slot readings draw.
    private static func window(top offset: CGFloat, viewportHeight: CGFloat, months: [Date],
                               tops: [CGFloat], heights: [CGFloat]) -> MonthWindow {
        var near: Set<Date> = []
        var current = months.first
        for (index, month) in months.enumerated() {
            let top = tops[index] - offset
            if top < 2 * viewportHeight && top + heights[index] > -viewportHeight { near.insert(month) }
            if top <= 8 { current = month }
        }
        return MonthWindow(near: near, current: current)
    }

    /// Twelve more months above the oldest, which stays where it is: the
    /// added months push it down by their heights.
    private func extendMonths(_ months: [Date]) {
        guard let first = months.first,
              let earlier = Calendar.current.date(byAdding: .month, value: -12, to: first) else { return }
        rangeFirst = earlier
        let added = CalendarLayout.months(from: earlier, through: first).dropLast()
        let shift = added.reduce(0) { $0 + CalendarView.monthHeight($1, grid: grid) }
        // The taller content lays out first; the scroll follows a beat later.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            position.scrollTo(y: CalendarView.earlierRowHeight + shift)
        }
    }

    /// Put `month` at the top, widening the range when it lies outside.
    /// A widened range lays out first; the scroll follows a beat later.
    private func showMonth(_ month: Date, animated: Bool) {
        let current = months
        var widened = false
        if let first = current.first, month < first { rangeFirst = month; widened = true }
        if let last = current.last, month >= last {
            rangeLast = Calendar.current.date(byAdding: .month, value: 1, to: month)
            widened = true
        }
        scrolledMonth = month
        let all = CalendarView.monthRange(current: model.history.calendarMonth,
                                          first: rangeFirst, last: rangeLast)
        guard let index = all.firstIndex(of: month) else { return }
        let y = CalendarView.earlierRowHeight
            + all[..<index].reduce(0) { $0 + CalendarView.monthHeight($1, grid: grid) }
        let scroll = {
            if animated {
                withAnimation(.snappy) { position.scrollTo(y: y) }
            } else {
                position.scrollTo(y: y)
            }
        }
        if widened {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05, execute: scroll)
        } else {
            scroll()
        }
    }
}

/// `PositionedMonthScroll`'s window onto the months: compared on every
/// scroll frame, stored only when it changes.
private struct MonthWindow: Equatable {
    var near: Set<Date> = []
    var current: Date?
}

/// A month's place in the month scroll: its computed height always, its
/// section only near the viewport. A view of its own with plain-value
/// inputs (#346): the scroll re-runs the reader content that builds the
/// slots on every frame, and SwiftUI skips a slot whose inputs are equal —
/// so a frame rebuilds no day cards.
private struct MonthSlot: View {
    let month: Date
    let height: CGFloat
    let grid: CalendarLayout.MonthGrid
    let isNear: Bool

    var body: some View {
        Color.clear
            .frame(height: height)
            .overlay(alignment: .top) {
                if isNear {
                    MonthSection(month: month, grid: grid, titled: true)
                }
            }
    }
}

/// One month: its title row, then whole weeks of day cards. It loads its
/// own month; the load task keys on the data version so a mutation
/// refetches in place. Its own view, so a month's data arriving rebuilds
/// the sections, not the whole calendar (#346).
private struct MonthSection: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openAppSection) private var openAppSection
    let month: Date
    let grid: CalendarLayout.MonthGrid
    let titled: Bool

    var body: some View {
        let history = model.history
        let days = CalendarLayout.monthGridDays(month: month)
        let rows = days.count / 7
        let interval = HistoryModel.monthInterval(of: month)
        let spans = history.monthSpans(for: month)
        // One gap down and across, the grid centred in the width (#365).
        VStack(alignment: .leading, spacing: grid.gap) {
            if titled {
                Text(month.formatted(.dateTime.month(.wide).year()))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .frame(height: CalendarLayout.MonthGrid.titleBand)
                    .padding(.horizontal, 4)
            }
            ForEach(0..<rows, id: \.self) { row in
                HStack(spacing: grid.gap) {
                    ForEach(days[row * 7..<(row + 1) * 7], id: \.self) { day in
                        cell(day, spans: spans, inMonth: interval.contains(day))
                    }
                }
                .frame(height: grid.side)
            }
        }
        .frame(width: grid.width, alignment: .leading)
        .frame(maxWidth: .infinity)
        .padding(.vertical, grid.gap)
        .task(id: "\(month.timeIntervalSince1970)-\(history.monthDataVersion)") {
            await history.loadMonthIfNeeded(month)
        }
    }

    private func cell(_ dayStart: Date, spans: [TimeSpan], inMonth: Bool) -> some View {
        let calendar = Calendar.current
        let history = model.history
        let end = calendar.date(byAdding: .day, value: 1, to: dayStart) ?? dayStart
        let day = DateInterval(start: dayStart, end: end)
        let groups = CalendarLayout.dayGroups(spans: spans, day: day)
        let total = groups.reduce(0) { $0 + $1.seconds }
        let topSet = history.calendarSetup.showDayIcons
            ? CalendarLayout.topSet(spans: spans, day: day, sets: model.tagSets,
                                    quicks: { model.quickLabels(for: $0) })
            : nil

        return Button {
            history.showDay(dayStart, switchingMode: true)
        } label: {
            DayCard(dayStart: dayStart, side: grid.side, inMonth: inMonth,
                    isToday: day.contains(Date()), isFuture: dayStart > Date(),
                    groups: groups, total: total,
                    topSet: topSet, color: { color(for: $0) })
        }
        .buttonStyle(.plain)
        .accessibilityLabel(dayStart.formatted(.dateTime.weekday(.wide).month().day()))
        .accessibilityValue(total > 0 ? CalendarLayout.durationLabel(total) : "nothing marked")
        .help(String(localized: .calendarShowThisDay))
        .contextMenu {
            Button(String(localized: .commonShowInLog), systemImage: "list.bullet.rectangle") {
                model.history.requestLog(filter: LogFilter(window: day))
                openAppSection(.log)
            }
        }
    }

    private func color(for label: SpanLabel?) -> Color {
        if let label {
            return model.tagColor(for: label.key, value: label.value)
        }
        return .gray
    }
}

/// Where a month slot sits against the viewport, as the two lines that
/// matter: drawn (within a page of it) and passed (its top above the top
/// edge). `onGeometryChange` compares it, so a scroll frame that crosses
/// neither line changes no state.
private struct MonthSlotPlace: Equatable {
    var near: Bool
    var passed: Bool
}

private struct CalendarSegment: Identifiable {
    let span: TimeSpan
    let interval: DateInterval
    /// 0 for a block with nothing under it; each level indents it.
    let depth: Int
    var id: String { "\(span.id)-\(Int(interval.start.timeIntervalSince1970))" }
}


/// The block's surface: a light wash of the block colour over the grid,
/// with a solid bar of it down the leading edge — the region says when,
/// and the chips, at full colour on top, are what the eye lands on. A
/// running span wears the accent border.
private struct BlockSurface: ViewModifier {
    let color: Color
    let running: Bool
    /// Drawn over another block (an overlap cascade): a ring of the
    /// background parts the two.
    var raised = false

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 6, style: .continuous)
        content
            .background {
                // An opaque base under the wash: a cascaded block must hide
                // the one beneath it, not mix with it.
                ZStack(alignment: .leading) {
                    shape.fill(.background)
                    shape.fill(color.opacity(0.2))
                    Rectangle().fill(color).frame(width: 3)
                }
                .clipShape(shape)
            }
            .overlay(shape.strokeBorder(running ? Color.accentColor : color.opacity(0.45),
                                        lineWidth: running ? 1.5 : 0.5))
            .background {
                if raised { shape.inset(by: -1.5).fill(.background) }
            }
    }
}

/// A mark on a block: the `TagPill` capsule at the block's type size, so
/// a half-hour row still has room for it.
private struct BlockChip: View {
    let label: SpanLabel
    let fontSize: CGFloat
    let color: Color

    var body: some View {
        Text(label.value.isEmpty ? label.key : "\(label.key): \(label.value)")
            .font(.system(size: fontSize, weight: .medium))
            .lineLimit(1)
            .padding(.horizontal, 5)
            .padding(.vertical, 1.5)
            .background(Capsule().fill(color))
            .foregroundStyle(color.contrastingTextColor)
    }
}

/// A month-view day (#304): a rounded square *filled* with the day's colour
/// distribution — the pie's sectors, clockwise from twelve, largest first
/// (the History donut's convention), clipped to the card — with the day
/// number top-leading, the total bottom-trailing, and the top tally set's
/// icon on a glass disc in the middle. A past day with nothing marked is
/// the same card unfilled, so the grid stays regular; a future day is its
/// number alone — an empty card there read as a gap in the record. Today
/// wears an accent ring; days of the neighbouring months fade.
private struct DayCard: View {
    let dayStart: Date
    let side: CGFloat
    let inMonth: Bool
    let isToday: Bool
    let isFuture: Bool
    let groups: [CalendarLayout.DayGroup]
    let total: TimeInterval
    let topSet: TagSet?
    let color: (SpanLabel?) -> Color

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: side * 0.22, style: .continuous)
    }
    private var filled: Bool { total > 0 }
    /// Caption ink: white over the colour fill, secondary on an empty card.
    private var ink: Color { filled ? .white : .secondary }

    var body: some View {
        ZStack {
            if filled {
                pie.clipShape(shape)
            } else if isFuture {
                Color.clear
            } else {
                shape.fill(.quaternary.opacity(0.6))
                shape.strokeBorder(.quaternary, lineWidth: 1)
            }
            if let topSet, side >= 44 {
                Circle()
                    .fill(.ultraThinMaterial)
                    .frame(width: side * 0.44, height: side * 0.44)
                    .overlay {
                        TagSetIcon(set: topSet, size: side * 0.2, weight: .semibold)
                            .foregroundStyle(.primary)
                    }
                    .shadow(color: .black.opacity(0.15), radius: 2, y: 1)
            }
        }
        .overlay(alignment: .topLeading) {
            Text(dayStart.formatted(.dateTime.day()))
                .font(.system(size: max(9, side * 0.14), weight: isToday ? .bold : .semibold))
                .monospacedDigit()
                .padding(.leading, side * 0.1)
                .padding(.top, side * 0.07)
        }
        .overlay(alignment: .bottomTrailing) {
            if filled, side >= 56 {
                Text(CalendarLayout.durationLabel(total))
                    .font(.system(size: max(8, side * 0.11), weight: .medium).monospacedDigit())
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .padding(.trailing, side * 0.09)
                    .padding(.bottom, side * 0.07)
            }
        }
        .foregroundStyle(ink)
        .shadow(color: filled ? .black.opacity(0.35) : .clear, radius: 1.5, y: 0.5)
        .overlay {
            if isToday {
                shape.strokeBorder(Color.accentColor, lineWidth: 2)
            }
        }
        .frame(width: side, height: side)
        .contentShape(shape)
        .opacity(inMonth ? 1 : 0.35)
    }

    /// Sectors from the centre, with a radius past the corners so the
    /// clip is what shapes the card.
    private var pie: some View {
        Canvas { context, size in
            let radius = hypot(size.width, size.height) / 2 + 1
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            var angle = Angle.degrees(-90)
            for group in groups where total > 0 {
                let sweep = Angle.degrees(360 * group.seconds / total)
                var path = Path()
                path.move(to: center)
                path.addArc(center: center, radius: radius,
                            startAngle: angle, endAngle: angle + sweep, clockwise: false)
                path.closeSubpath()
                context.fill(path, with: .color(color(group.label).opacity(0.92)))
                angle += sweep
            }
        }
    }
}

/// `CalendarView.scrollTrack`: written on every scroll frame, read only by
/// actions and when a grid is built, so it is no view state.
private final class ScrollTrack {
    var offset: CGFloat = 0
    var topHour: Double = 8
}

/// The hour a change of scale holds in place, and how far below the
/// viewport's top it sits.
private struct ZoomAnchor {
    var hour: Double
    var screenY: CGFloat
}

/// One trip of the grid's `ScrollPosition`: the offset, and a serial, so
/// the same offset twice is still two trips.
private struct GridScrollRequest: Equatable {
    var y: CGFloat
    var serial: Int
}

/// The time grid's scroll (#340, #373). On OS 18 a `ScrollPosition` takes
/// every scale change to its anchored offset, and the default anchor sets
/// only the initial offset — the one-argument anchor also governs content
/// size changes, and it pulled every zoom back towards the grid's top.
/// OS 17 has neither: the anchor is the one-argument form, and the view
/// re-anchors through `ScrollViewReader` (`CalendarView.keepTopHour`).
private struct GridScroll: ViewModifier {
    var request: GridScrollRequest?
    var initialAnchor: UnitPoint
    /// The scroll offset from the content's top, as it changes (OS 18).
    var onOffset: (CGFloat) -> Void

    static var isAvailable: Bool {
        if #available(iOS 18.0, macOS 15.0, *) { true } else { false }
    }

    func body(content: Content) -> some View {
        if #available(iOS 18.0, macOS 15.0, *) {
            content.modifier(Live(request: request, initialAnchor: initialAnchor, onOffset: onOffset))
        } else {
            content.defaultScrollAnchor(initialAnchor)
        }
    }

    @available(iOS 18.0, macOS 15.0, *)
    private struct Live: ViewModifier {
        var request: GridScrollRequest?
        var initialAnchor: UnitPoint
        var onOffset: (CGFloat) -> Void
        @State private var position = ScrollPosition()

        func body(content: Content) -> some View {
            content
                .scrollPosition($position)
                .defaultScrollAnchor(initialAnchor, for: .initialOffset)
                .onScrollGeometryChange(for: CGFloat.self) { geometry in
                    geometry.contentOffset.y + geometry.contentInsets.top
                } action: { _, offset in
                    onOffset(offset)
                }
                .onChange(of: request) { _, request in
                    if let request { position.scrollTo(y: request.y) }
                }
        }
    }
}

private extension View {
    func gridScroll(request: GridScrollRequest?, initialAnchor: UnitPoint,
                    onOffset: @escaping (CGFloat) -> Void) -> some View {
        modifier(GridScroll(request: request, initialAnchor: initialAnchor, onOffset: onOffset))
    }
}

/// A run's "+n" pill (#373): where it sits, what it counts, and the hours
/// it covers, from the grid's day start — what a tap zooms to.
private struct ClusterPill: Identifiable {
    var id: String
    var top: CGFloat
    var count: Int
    var start: Double
    var end: Double
    var splitHourHeight: Double
    var accessibilityRange: String
}

#if os(iOS)
/// A zoom-row button's glass: Liquid Glass on iOS 26, a bordered button on
/// the material before it.
private struct ZoomGlassButton: ViewModifier {
    var shape: ButtonBorderShape

    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content
                .buttonStyle(.glass)
                .buttonBorderShape(shape)
        } else {
            content
                .buttonStyle(.bordered)
                .buttonBorderShape(shape)
                .background(.regularMaterial, in: Capsule())
        }
    }
}

/// The row's buttons share one glass container on iOS 26, so they read
/// and morph as one set of controls.
private struct ZoomGlassGroup: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            GlassEffectContainer(spacing: 10) { content }
        } else {
            content
        }
    }
}
#endif

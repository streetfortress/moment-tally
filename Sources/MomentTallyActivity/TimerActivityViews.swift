#if os(iOS)
import AppIntents
import SwiftUI

// The presentations of the timers' Live Activity (#374), after the Paper
// mockup on the "Live Activity" page. The widget extension assembles them
// into an `ActivityConfiguration` (ios/Widgets): it owns the Stop
// intent's type, so every view that holds the button is generic over it
// and takes a span id → intent factory.
//
// The banner has two shapes:
// - one timer: the tally's icon and name large, the marks as one line of
//   chips below; a blank timer's chips stand in for the name, on up to
//   two lines;
// - several timers: a row per span (icon, name or chips, clock, Stop),
//   then "+N more running".
// The compact and minimal island are a glanceable value: the oldest
// span's icon and clock, as the Mac's menu bar shows one clock.

typealias Row = TimerActivityAttributes.Row

/// The Lock Screen banner, also the island's stand-in on devices without
/// one.
public struct TimerActivityBanner<Stop: AppIntent>: View {
    var state: TimerActivityAttributes.ContentState
    var stop: (Int) -> Stop

    public init(state: TimerActivityAttributes.ContentState,
                stop: @escaping (Int) -> Stop) {
        self.state = state
        self.stop = stop
    }

    public var body: some View {
        Group {
            if state.rows.count == 1, state.moreRunning == 0, let row = state.rows.first {
                SingleTimer(row: row, stop: stop(row.spanID))
                    .padding(16)
            } else {
                TimerActivityRows(state: state, stop: stop)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 6)
            }
        }
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
    }
}

/// The banner for one timer.
struct SingleTimer<Stop: AppIntent>: View {
    var row: Row
    var stop: Stop

    var body: some View {
        if let title = row.title {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 12) {
                    TallyIconTile(row: row, side: 44)
                    Text(title)
                        .font(.system(size: 24, weight: .semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    clockAndStop
                }
                if !row.chips.isEmpty {
                    ChipLine(row: row, fontSize: 13, maxLines: 1)
                        .padding(.leading, 56)
                }
            }
        } else {
            HStack(spacing: 12) {
                if row.icon != nil {
                    TallyIconTile(row: row, side: 44)
                }
                ChipLine(row: row, fontSize: 16, maxLines: 2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                clockAndStop
            }
        }
    }

    /// The timer text always claims its frame's full width, so the frame
    /// is sized for "0:00:00" (105 pt at 28 pt semibold), not the widest
    /// clock: past ten hours the digits shrink rather than push the name
    /// out. The system ends an activity at 8 hours, so that takes a span
    /// that started long before its activity.
    private var clockAndStop: some View {
        HStack(spacing: 10) {
            ElapsedClock(start: row.start)
                .font(.system(size: 28, weight: .semibold))
                .frame(maxWidth: 112, alignment: .trailing)
            TimerActivityStopButton(stop: stop, label: row.spokenName, side: 40)
        }
    }
}

/// A row per running span, then the count of the rest: the banner for
/// several timers, and the expanded island for any number.
public struct TimerActivityRows<Stop: AppIntent>: View {
    var state: TimerActivityAttributes.ContentState
    var stop: (Int) -> Stop

    public init(state: TimerActivityAttributes.ContentState,
                stop: @escaping (Int) -> Stop) {
        self.state = state
        self.stop = stop
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(state.rows.enumerated()), id: \.element.id) { index, row in
                if index > 0 {
                    Rectangle()
                        .fill(.white.opacity(0.12))
                        .frame(height: 1)
                        .padding(.leading, 46)
                }
                HStack(spacing: 12) {
                    TallyIconTile(row: row, side: 34)
                    Group {
                        if let title = row.title {
                            Text(title)
                                .font(.system(size: 19, weight: .semibold))
                                .lineLimit(1)
                                .minimumScaleFactor(0.85)
                        } else {
                            ChipLine(row: row, fontSize: 14, maxLines: 1)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    // "0:00:00" is 89 pt at this size.
                    ElapsedClock(start: row.start)
                        .font(.system(size: 24, weight: .semibold))
                        .frame(maxWidth: 96, alignment: .trailing)
                    TimerActivityStopButton(stop: stop(row.spanID),
                                            label: row.spokenName, side: 34)
                }
                .frame(height: 56)
            }
            if state.moreRunning > 0 {
                Text(.timerActivityPlusMoreRunning(state.moreRunning))
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(.secondary)
                    .padding(.leading, 46)
                    .padding(.bottom, 8)
            }
        }
    }
}

/// The compact island's leading side: the oldest span's icon, and a count
/// badge when others run.
public struct TimerActivityCompactLeading: View {
    var state: TimerActivityAttributes.ContentState

    public init(state: TimerActivityAttributes.ContentState) {
        self.state = state
    }

    public var body: some View {
        HStack(spacing: 6) {
            if let row = state.rows.first {
                TallyIconTile(row: row, side: 22)
            }
            let others = state.rows.count - 1 + state.moreRunning
            if others > 0 {
                Text(verbatim: "+\(others)")
                    .font(.system(size: 12, weight: .semibold))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 1)
                    .background(.white.opacity(0.16), in: .capsule)
                    .accessibilityLabel(String(localized: .timerActivityMoreRunning(others)))
            }
        }
        .padding(.leading, 2)
    }
}

/// The compact island's trailing side: the oldest span's clock, in its
/// color. A fixed width, or the timer text claims the widest string it
/// can ever show.
public struct TimerActivityCompactTrailing: View {
    var state: TimerActivityAttributes.ContentState

    public init(state: TimerActivityAttributes.ContentState) {
        self.state = state
    }

    public var body: some View {
        if let row = state.rows.first {
            ElapsedClock(start: row.start)
                .font(.system(size: 15, weight: .semibold))
                .frame(width: 64, alignment: .trailing)
                .foregroundStyle(Color(activityHex: row.tint.hex))
        }
    }
}

/// The minimal island, when another app shares the island: the oldest
/// span's icon.
public struct TimerActivityMinimal: View {
    var state: TimerActivityAttributes.ContentState

    public init(state: TimerActivityAttributes.ContentState) {
        self.state = state
    }

    public var body: some View {
        if let row = state.rows.first {
            TallyIconTile(row: row, side: 22)
        }
    }
}

/// The Stop control. Its intent stops the span in the app's process.
struct TimerActivityStopButton<Stop: AppIntent>: View {
    var stop: Stop
    var label: String
    var side: CGFloat

    var body: some View {
        Button(intent: stop) {
            RoundedRectangle(cornerRadius: side * 0.075)
                .fill(.white)
                .frame(width: side * 0.35, height: side * 0.35)
                .frame(width: side, height: side)
                .background(.white.opacity(0.16), in: .circle)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(String(localized: .timerActivityStop(label)))
    }
}

/// The elapsed clock. `Text(timerInterval:)` counts up on its own, so
/// nothing updates the activity per second. Monospaced digits keep its
/// width steady while it ticks. One line, always: the timer text wraps
/// at the colon before it shrinks, so a span past an hour read "1:47:" over
/// "51" on an iPhone 12 Pro. The callers size their frames for "0:00:00"
/// (measured, not guessed); the scale factor covers ten hours and more.
struct ElapsedClock: View {
    var start: Date

    var body: some View {
        Text(timerInterval: start...Date.distantFuture, countsDown: false)
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.75)
            .multilineTextAlignment(.trailing)
    }
}

/// A span's icon on its tally's color, as on the launcher card. A blank
/// timer gets a neutral stopwatch, so the rows' columns stay aligned.
struct TallyIconTile: View {
    var row: Row
    var side: CGFloat

    var body: some View {
        let glyph = side * 0.55
        ZStack {
            switch row.icon {
            case .symbol(let name):
                tile(Color(activityHex: row.tint.hex))
                Image(systemName: name)
                    .font(.system(size: glyph * 0.85, weight: .semibold))
                    .foregroundStyle(row.tint.darkContent ? .black : .white)
            case .mark:
                tile(Color(activityHex: row.tint.hex))
                TallyMarkShape()
                    .fill(row.tint.darkContent ? .black : .white)
                    .frame(width: glyph, height: glyph)
            case nil:
                tile(Color(white: 0.17))
                Image(systemName: "stopwatch")
                    .font(.system(size: glyph * 0.85, weight: .medium))
                    .foregroundStyle(Color(white: 0.68))
            }
        }
        .frame(width: side, height: side)
        .accessibilityHidden(true)
    }

    private func tile(_ color: Color) -> some View {
        RoundedRectangle(cornerRadius: side * 0.25, style: .continuous)
            .fill(color)
    }
}

/// A span's marks as chips, on at most `maxLines` lines. The chips that do
/// not fit fold into a "+N" chip, and so do the marks the app did not send.
/// A blank timer with no mark at all reads "Blank timer".
struct ChipLine: View {
    var row: Row
    var fontSize: CGFloat
    var maxLines: Int

    var body: some View {
        if row.chips.isEmpty {
            Text(.timerActivityBlankTimer)
                .font(.system(size: fontSize + 3, weight: .semibold))
                .lineLimit(1)
        } else {
            let total = row.chips.count + row.moreChips
            ChipFlow(maxLines: maxLines, spacing: fontSize * 0.4) {
                ForEach(Array(row.chips.enumerated()), id: \.offset) { _, chip in
                    ChipLabel(text: chip.text,
                              fill: Color(activityHex: chip.swatch.hex),
                              ink: chip.swatch.darkContent ? .black : .white,
                              fontSize: fontSize)
                }
                // One badge per count the flow can need; it shows one.
                ForEach(1...total, id: \.self) { count in
                    ChipLabel(text: "+\(count)", fill: .white.opacity(0.16),
                              ink: Color(white: 0.9), fontSize: fontSize)
                        .layoutValue(key: ChipFlowBadge.self, value: count)
                }
            }
            .clipped()
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(row.chips.map(\.text).joined(separator: ", "))
        }
    }
}

struct ChipLabel: View {
    var text: String
    var fill: Color
    var ink: Color
    var fontSize: CGFloat

    var body: some View {
        Text(text)
            .font(.system(size: fontSize, weight: .semibold))
            .lineLimit(1)
            .foregroundStyle(ink)
            .padding(.horizontal, fontSize * 0.65)
            .padding(.vertical, fontSize * 0.22)
            .background(fill, in: .capsule)
    }
}

/// Which "+N" a subview of `ChipFlow` is; 0 for a chip.
struct ChipFlowBadge: LayoutValueKey {
    static let defaultValue = 0
}

/// Lays out chips left to right on at most `maxLines` lines. It keeps as
/// many chips as fit with the badge for the rest, and parks every other
/// subview outside its bounds, which the caller clips. A layout, not
/// `ViewThatFits`, because the badge's number depends on how many fit.
struct ChipFlow: Layout {
    var maxLines: Int
    var spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews,
                      cache: inout ()) -> CGSize {
        let plan = plan(width: proposal.width ?? .infinity, subviews: subviews)
        return CGSize(width: proposal.width ?? plan.width, height: plan.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize,
                       subviews: Subviews, cache: inout ()) {
        let plan = plan(width: bounds.width, subviews: subviews)
        let parked = CGPoint(x: bounds.maxX + 10_000, y: bounds.minY)
        for index in subviews.indices {
            if let slot = plan.slots[index] {
                subviews[index].place(
                    at: CGPoint(x: bounds.minX + slot.origin.x,
                                y: bounds.minY + slot.origin.y),
                    proposal: ProposedViewSize(slot.size))
            } else {
                subviews[index].place(at: parked, proposal: .zero)
            }
        }
    }

    private struct Plan {
        var slots: [Int: CGRect] = [:]
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    private func plan(width: CGFloat, subviews: Subviews) -> Plan {
        let chips = subviews.indices.filter { subviews[$0][ChipFlowBadge.self] == 0 }
        let badges = Dictionary(
            subviews.indices.compactMap { index -> (Int, Int)? in
                let count = subviews[index][ChipFlowBadge.self]
                return count > 0 ? (count, index) : nil
            },
            uniquingKeysWith: { first, _ in first })
        let unsent = badges.count - chips.count

        // Most chips first; the first arrangement that fits wins.
        for kept in stride(from: chips.count, through: 1, by: -1) {
            var items = Array(chips.prefix(kept))
            let hidden = chips.count - kept + unsent
            if hidden > 0, let badge = badges[hidden] { items.append(badge) }
            if let plan = flow(items, width: width, subviews: subviews) {
                return plan
            }
        }
        // Not even one chip fits whole: the first chip, cut to the width.
        guard let first = chips.first else { return Plan() }
        let size = subviews[first].sizeThatFits(.unspecified)
        let cut = CGSize(width: min(size.width, width), height: size.height)
        return Plan(slots: [first: CGRect(origin: .zero, size: cut)],
                    width: cut.width, height: cut.height)
    }

    private func flow(_ items: [Int], width: CGFloat, subviews: Subviews) -> Plan? {
        var plan = Plan()
        var x: CGFloat = 0, y: CGFloat = 0, lineHeight: CGFloat = 0, lines = 1
        for index in items {
            let size = subviews[index].sizeThatFits(.unspecified)
            if x > 0, x + size.width > width {
                lines += 1
                if lines > maxLines { return nil }
                x = 0
                y += lineHeight + spacing
                lineHeight = 0
            }
            if size.width > width { return nil }
            plan.slots[index] = CGRect(origin: CGPoint(x: x, y: y), size: size)
            x += size.width + spacing
            lineHeight = max(lineHeight, size.height)
            plan.width = max(plan.width, x - spacing)
        }
        plan.height = y + lineHeight
        return plan
    }
}

extension TimerActivityAttributes.Row {
    /// The span as a screen reader names it: the tally, else its marks.
    var spokenName: String {
        if let title { return title }
        if chips.isEmpty { return String(localized: .timerActivityBlankTimer2) }
        return chips.map(\.text).joined(separator: ", ")
    }
}

extension Color {
    /// `#rrggbb` to a color. The kit has its own parser, but the widget
    /// extension links only this module; an unreadable string reads as
    /// the app's blue, the default color of a new mark key.
    public init(activityHex hex: String) {
        let digits = hex.hasPrefix("#") ? String(hex.dropFirst()) : hex
        guard digits.count == 6, let value = UInt32(digits, radix: 16) else {
            self = Color(red: 0x21 / 255, green: 0x96 / 255, blue: 0xf3 / 255)
            return
        }
        self = Color(red: Double((value >> 16) & 0xff) / 255,
                     green: Double((value >> 8) & 0xff) / 255,
                     blue: Double(value & 0xff) / 255)
    }
}
#endif

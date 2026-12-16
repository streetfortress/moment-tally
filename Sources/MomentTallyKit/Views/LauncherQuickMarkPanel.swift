import SwiftUI
import MomentTallyCore

/// The launcher card grid both launchers lay out (#255, #376): `columns`
/// equal-width slots per row, in reading order. Rows take their tallest
/// card, so a card that grows (a large text size) takes its neighbors with
/// it rather than leaving a ragged row. No card changes its slot when one
/// opens: the quick-mark panel floats over the grid, in the frame
/// `panelFrame` gives.
package struct LauncherRowLayout: Layout {
    package var columns: Int
    package var spacing: CGFloat

    package init(columns: Int, spacing: CGFloat) {
        self.columns = columns
        self.spacing = spacing
    }

    /// The two slots the quick-mark panel covers for the card at `index`,
    /// whose frame in the grid is `card`: two slots wide (one in a one-column
    /// grid), in the card's row. It opens out from under the pointer: a card
    /// in the left half takes the slot to its right, one in the right half
    /// the slot to its left.
    package static func panelFrame(card: CGRect, index: Int, columns: Int,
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

    package func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews,
                              cache: inout ()) -> CGSize {
        let width = proposal.replacingUnspecifiedDimensions().width
        let (_, height) = slots(width: width, subviews: subviews)
        return CGSize(width: width, height: height)
    }

    package func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize,
                               subviews: Subviews, cache: inout ()) {
        let (frames, _) = slots(width: bounds.width, subviews: subviews)
        for (index, frame) in frames.enumerated() {
            subviews[index].place(at: CGPoint(x: bounds.minX + frame.minX,
                                              y: bounds.minY + frame.minY),
                                  proposal: ProposedViewSize(frame.size))
        }
    }
}

/// Each card's bounds in the grid, by tally, so the panel can be placed
/// over the card that opened it.
package struct LauncherCardBounds: PreferenceKey {
    package static var defaultValue: [TagSet.ID: Anchor<CGRect>] { [:] }

    package static func reduce(value: inout [TagSet.ID: Anchor<CGRect>],
                               nextValue: () -> [TagSet.ID: Anchor<CGRect>]) {
        value.merge(nextValue()) { $1 }
    }
}

/// The open card's quick marks (#299), on glass over the two slots the
/// card and one neighbor hold, and past them by `QuickMarkPanel.outset`
/// on every side: the glass overflows the cards into the gutter. `card`
/// is the opened card's frame in the grid: the panel takes its row and
/// its height from it, grows taller when the chips wrap, and lifts off
/// it as it arrives. The content keeps the card's own inset, so the
/// name sits where it would on the card. A tap or click on the panel off
/// a chip dismisses it, as one anywhere else on the launcher does. The
/// grid that owns the open state places this in an
/// `overlayPreferenceValue(LauncherCardBounds.self)`, one per open card.
package struct LauncherQuickMarkPanel: View {
    package let set: TagSet
    /// The opened card's frame, in the grid's coordinate space.
    package let card: CGRect
    /// The card's index in the grid, for the slot it opens out into.
    package let index: Int
    package let columns: Int
    package let spacing: CGFloat
    /// Every chip's start.
    package let start: ([SpanLabel]) async -> Void
    /// A close with nothing else happening: the grid plays its haptic (iOS)
    /// and folds the panel.
    package let dismiss: () -> Void

    package init(set: TagSet, card: CGRect, index: Int, columns: Int,
                 spacing: CGFloat, start: @escaping ([SpanLabel]) async -> Void,
                 dismiss: @escaping () -> Void) {
        self.set = set
        self.card = card
        self.index = index
        self.columns = columns
        self.spacing = spacing
        self.start = start
        self.dismiss = dismiss
    }

    package var body: some View {
        let outset = QuickMarkPanel.outset
        let frame = LauncherRowLayout.panelFrame(card: card, index: index,
                                                 columns: columns,
                                                 spacing: spacing)
            .insetBy(dx: -outset, dy: -outset)
        let name = set.name.isEmpty ? "Untitled" : set.name
        TagSetQuickMarks(set: set, start: start)
            .padding(.horizontal, outset)
            .frame(width: frame.width)
            .frame(minHeight: frame.height)
            .contentShape(.rect(cornerRadius: QuickMarkPanel.radius))
            .onTapGesture { dismiss() }
            // The panel is a small modal: VoiceOver stays on its chips
            // until one starts or the escape gesture closes it.
            .accessibilityElement(children: .contain)
            .accessibilityLabel(String(localized: .launcherQuickMarks(name)))
            .accessibilityAddTraits(.isModal)
            .accessibilityAction(.escape) { dismiss() }
            // The transition places the panel as well as lifting it: see
            // `QuickMarkLift.position`.
            .transition(QuickMarkLift(
                position: frame.origin,
                origin: card.offsetBy(dx: -frame.minX, dy: -frame.minY)))
    }
}

/// How the quick-mark panel arrives over the launcher grid and leaves it
/// (#299). The grid does not move. The glass comes up over the opened card,
/// at the card's own frame, and stretches sideways across the neighbor into
/// the panel's two slots and a little past them; the name and the chips
/// come in once the glass is most of the way there. Leaving runs the same
/// path backward, so the content is gone before the glass has moved far.
///
/// The reference is the system toggle's thumb: it lifts into glass, it
/// stretches as it travels, it settles. The cards are not glass, so the
/// system's matched-geometry glass morph has nothing to morph from; the
/// shape is driven here and the material comes from `quickMarkGlass`.
package struct QuickMarkLift: Transition {
    /// Where the panel sits in the grid. The transition applies the offset
    /// itself, after the glass: SwiftUI applies a transition outside every
    /// modifier that follows it, so an `offset` on the panel would move
    /// the content and leave this glass, and its clip, behind at the
    /// grid's corner.
    package var position: CGPoint
    /// The opened card's frame, in the panel's own coordinate space.
    package var origin: CGRect

    package init(position: CGPoint, origin: CGRect) {
        self.position = position
        self.origin = origin
    }

    package func body(content: Content, phase: TransitionPhase) -> some View {
        content
            .modifier(QuickMarkLiftEffect(progress: phase.isIdentity ? 1 : 0,
                                          origin: origin))
            .offset(x: position.x, y: position.y)
    }
}

/// One frame of the lift: 0 is the glass on the card, 1 the settled panel.
/// A spring carries `progress` a little past 1, which is what stretches the
/// glass past its frame before it settles.
private struct QuickMarkLiftEffect: ViewModifier, Animatable {
    var progress: CGFloat
    var origin: CGRect
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    func body(content: Content) -> some View {
        // Reduce Motion: no travel. The panel comes up in place.
        let shape = QuickMarkLiftShape(origin: origin,
                                       progress: reduceMotion ? 1 : progress)
        // The glass is an empty layer under the content, sized to it, not
        // a material on the content itself: with the material on the
        // content, the Mac (macOS 26) showed the pane of glass and nothing
        // on it (PR #399 review). A `background`, not a ZStack sibling: a
        // sibling `Color.clear` takes the whole overlay, and the glass
        // covered the grid.
        content
            .opacity(reduceMotion ? 1 : Self.ramp(progress, from: 0.55, to: 0.9))
            .clipShape(shape)
            .background { Color.clear.quickMarkGlass(in: shape) }
            .opacity(reduceMotion ? Self.ramp(progress, from: 0, to: 1)
                                  : Self.ramp(progress, from: 0, to: 0.2))
    }

    /// 0 below `from`, 1 above `to`, eased between. Two uses: the glass
    /// comes up over the card in the first fifth of the travel, so it
    /// neither pops onto the card nor, on the way back, sits on it through
    /// the spring's tail; and the content holds back until the glass is
    /// past half way. No long fade over a moving surface: that is what
    /// read as a ghost on the card this replaced.
    private static func ramp(_ value: CGFloat, from: CGFloat, to: CGFloat) -> CGFloat {
        let t = min(1, max(0, (value - from) / (to - from)))
        return t * t * (3 - 2 * t)
    }
}

/// The panel's outline partway through the lift: the card's frame and
/// corner radius at 0, the whole panel and its wider radius at 1.
private struct QuickMarkLiftShape: Shape {
    var origin: CGRect
    var progress: CGFloat

    func path(in rect: CGRect) -> Path {
        func mix(_ from: CGFloat, _ to: CGFloat) -> CGFloat {
            from + (to - from) * progress
        }
        let frame = CGRect(x: mix(origin.minX, rect.minX),
                           y: mix(origin.minY, rect.minY),
                           width: max(0, mix(origin.width, rect.width)),
                           height: max(0, mix(origin.height, rect.height)))
        return Path(roundedRect: frame,
                    cornerRadius: max(0, mix(QuickMarkPanel.cardRadius,
                                             QuickMarkPanel.radius)))
    }
}

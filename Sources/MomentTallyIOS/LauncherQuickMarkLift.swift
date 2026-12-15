#if os(iOS)
import SwiftUI
import MomentTallyCore
import MomentTallyKit

/// How the quick-mark panel arrives over the launcher grid and leaves it
/// (#299). The grid does not move. The glass comes up over the tapped card,
/// at the card's own frame, and stretches sideways across the neighbor into
/// the panel's two slots and a little past them; the name and the chips come in once the glass is
/// most of the way there. Leaving runs the same path backward, so the
/// content is gone before the glass has moved far.
///
/// The reference is the system toggle's thumb: it lifts into glass, it
/// stretches as it travels, it settles. The cards are not glass, so the
/// system's matched-geometry glass morph has nothing to morph from; the
/// shape is driven here and the material comes from `quickMarkGlass`.
struct QuickMarkLift: Transition {
    /// Where the panel sits in the grid. The transition applies the offset
    /// itself, after the glass: SwiftUI applies a transition outside every
    /// modifier that follows it, so an `offset` on the panel would move
    /// the content and leave this glass, and its clip, behind at the
    /// grid's corner.
    var position: CGPoint
    /// The tapped card's frame, in the panel's own coordinate space.
    var origin: CGRect

    func body(content: Content, phase: TransitionPhase) -> some View {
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
        content
            .opacity(reduceMotion ? 1 : Self.ramp(progress, from: 0.55, to: 0.9))
            .clipShape(shape)
            .quickMarkGlass(in: shape)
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

/// Each card's bounds in the grid, by tally, so the panel can be placed
/// over the card that opened it.
struct LauncherCardBounds: PreferenceKey {
    static var defaultValue: [TagSet.ID: Anchor<CGRect>] { [:] }

    static func reduce(value: inout [TagSet.ID: Anchor<CGRect>],
                       nextValue: () -> [TagSet.ID: Anchor<CGRect>]) {
        value.merge(nextValue()) { $1 }
    }
}
#endif

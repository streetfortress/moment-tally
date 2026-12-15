#if os(iOS)
import SwiftUI

/// The quick-mark panel's measurements (#299), shared by the launcher and
/// the Tallies editor's preview of it.
package enum QuickMarkPanel {
    /// How far the glass reaches past the cards under it, on every side.
    /// The overflow is the point: the edge of the glass sits in the gutter
    /// around the cards, and bends their colors through its rim.
    package static let outset: CGFloat = 8
    /// The launcher card's corner radius.
    package static let cardRadius: CGFloat = 10
    /// The panel's: concentric with the cards it covers.
    package static let radius: CGFloat = cardRadius + outset
}

/// The surface under a touch card's quick marks (#299): Liquid Glass with
/// no tint of its own, the material of the blank-timer button and the tab
/// bar, so the cards under it supply the color. A material with a soft
/// shadow before iOS 26.
///
/// Regular glass, not clear, for the reason the floating controls use it:
/// regular glass adapts to what passes under it, so the name and the chips
/// stay legible over any pair of cards. The system's Reduce Transparency
/// setting applies to the glass on its own.
private struct QuickMarkGlass<Surface: Shape>: ViewModifier {
    var shape: Surface

    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content
                .glassEffect(.regular, in: shape)
                // No system transition: the launcher drives this glass's
                // shape and opacity itself, frame by frame, and a second
                // animation of the material under that would not follow it.
                .glassEffectTransition(.identity)
        } else {
            content
                .background { shape.fill(.regularMaterial) }
                .shadow(color: .black.opacity(0.18), radius: 12, y: 4)
        }
    }
}

package extension View {
    /// The quick-mark panel's glass, in `shape`. The launcher passes the
    /// shape it is animating; the Tallies editor's preview a plain rounded
    /// rectangle.
    func quickMarkGlass(in shape: some Shape) -> some View {
        modifier(QuickMarkGlass(shape: shape))
    }
}
#endif

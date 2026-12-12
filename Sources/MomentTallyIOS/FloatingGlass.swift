#if os(iOS)
import SwiftUI

/// One definition of the app's floating glass, so every bar and floating
/// button reads as the same material as the system's tab bar: Liquid
/// Glass where the OS has it (iOS 26), a material capsule with a soft
/// shadow before that.
///
/// Regular glass, not clear: regular glass adapts to what passes under
/// it, darker over a light card and lighter over a dark one, so the label
/// stays legible over any card. Clear glass does not adapt, and white
/// text on it vanished over the light cards. The system's Reduce
/// Transparency setting applies to the glass on its own.
private struct FloatingGlass: ViewModifier {
    var interactive: Bool

    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.glassEffect(interactive ? .regular.interactive() : .regular,
                                in: .capsule)
        } else {
            content
                .background(.regularMaterial, in: Capsule())
                .shadow(color: .black.opacity(0.12), radius: 12, y: 4)
        }
    }
}

extension View {
    /// A floating control's glass capsule. `interactive` makes the glass
    /// react to touch, for a capsule that is itself one button.
    func floatingGlass(interactive: Bool = false) -> some View {
        modifier(FloatingGlass(interactive: interactive))
    }
}
#endif

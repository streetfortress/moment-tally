#if os(iOS)
import SwiftUI

/// How much a floating control lets the screen under it show through.
enum FloatingGlassLevel {
    /// The system's standard glass: legible over anything.
    case regular
    /// Clear glass, for a control that floats over content the user is
    /// meant to keep seeing (the launcher's cards). A light dimming layer
    /// under it keeps the label legible, as Apple's guidance asks.
    case clear
}

/// One definition of the app's floating glass, so every bar and floating
/// button reads as the same material. Liquid Glass where the OS has it
/// (iOS 26), a material capsule with a soft shadow before that. The
/// system's Reduce Transparency and Liquid Glass appearance settings
/// apply to the glass on their own.
private struct FloatingGlass: ViewModifier {
    var level: FloatingGlassLevel

    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            switch level {
            case .regular:
                content.glassEffect(.regular, in: .capsule)
            case .clear:
                content
                    .background(.black.opacity(0.12), in: .capsule)
                    .glassEffect(.clear.interactive(), in: .capsule)
            }
        } else {
            content
                .background(level == .clear ? AnyShapeStyle(.ultraThinMaterial)
                                             : AnyShapeStyle(.regularMaterial),
                            in: Capsule())
                .shadow(color: .black.opacity(0.12), radius: 12, y: 4)
        }
    }
}

extension View {
    /// A floating control's glass capsule at `level`. `.clear` also reacts
    /// to touch, since it backs a single button.
    func floatingGlass(_ level: FloatingGlassLevel = .regular) -> some View {
        modifier(FloatingGlass(level: level))
    }
}
#endif

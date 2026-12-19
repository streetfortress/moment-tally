import SwiftUI

/// The favicon's tally-mark geometry as a SwiftUI `Shape`: four rounded bars
/// and the -27° strike, in the website favicon's 64×64 box (the flat
/// simplification of the Resources/AppIcon.svg motif), scaled to whatever
/// rect it's asked to fill. The cross-platform source of truth —
/// the Mac's `Brand.tallyMark(size:inset:)` NSImage (BrandMac.swift) draws
/// the same geometry for the AppKit spots (menu bar, NSTabViewItem) that
/// need a template image rather than a view.
///
/// It lives here rather than in the kit because the widget extension draws
/// it too (a tally whose icon is the mark, #374), and the extension links
/// this module alone. The one file of the module not gated to iOS: the kit
/// imports it on both platforms.
public struct TallyMarkShape: Shape {
    public init() {}

    public func path(in rect: CGRect) -> Path {
        let scale = rect.width / 64
        var path = Path()
        for x: CGFloat in [11.25, 23.25, 35.25, 47.25] {
            path.addRoundedRect(in: CGRect(x: x, y: 7, width: 5.5, height: 50),
                                cornerSize: CGSize(width: 2.75, height: 2.75))
        }
        // The SVG's rotate(-27°) about the centre. (AppKit's flipped-axis
        // twin in BrandMac.swift spells it +27°.)
        let rotate = CGAffineTransform(translationX: 32, y: 32)
            .rotated(by: -27 * .pi / 180)
            .translatedBy(x: -32, y: -32)
        let strike = Path(roundedRect: CGRect(x: 3, y: 29.25, width: 58, height: 5.5),
                          cornerSize: CGSize(width: 2.75, height: 2.75))
            .applying(rotate)
        path.addPath(strike)
        return path.applying(
            CGAffineTransform(scaleX: scale, y: scale)
                .concatenating(CGAffineTransform(translationX: rect.minX, y: rect.minY)))
    }
}

import Foundation

extension Bundle {
    /// The kit's SwiftPM resource bundle: brand art and license texts
    /// (kit-owned since #125, both apps render them). The kit's string
    /// catalog rides in the same bundle, but nothing reaches it through
    /// this accessor: the build generates a symbol per catalog entry, and
    /// each symbol carries the bundle itself (#326, repo CLAUDE.md
    /// "Strings").
    ///
    /// `swift build`'s generated `Bundle.module` checks only the .app root
    /// and the absolute .build path of the machine that compiled the
    /// release — on any other machine it fatalErrors before the first
    /// frame. Look where the builds actually put the bundle (Mac:
    /// Contents/Resources via bundle-app.sh; iOS: the bundle root, where
    /// Xcode lands it under the same name), then fall back to `.module`
    /// for unbundled `swift run` builds, where the baked-in .build path is
    /// the right one.
    package static let kit: Bundle = {
        if let url = Bundle.main.resourceURL?
            .appendingPathComponent("MomentTally_MomentTallyKit.bundle"),
           let bundle = Bundle(url: url) { return bundle }
        return .module
    }()
}

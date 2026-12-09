import MomentTallyIOS
import SwiftUI

/// The entire Xcode app target: everything real lives in the package
/// (Sources/MomentTallyIOS and below), which this file can only reach
/// through that target's two `public` symbols — `package`-access symbols
/// stop at the package boundary, and SwiftPM derives -package-name from the
/// checkout directory, so the target can't portably join the boundary via
/// SWIFT_PACKAGE_NAME. The Mac twin is Sources/MomentTally/App.swift.
@main
struct MomentTallyApp: App {
    init() {
        BrandFonts.register()
    }

    var body: some Scene {
        WindowGroup {
            MomentTallyRootView()
        }
    }
}

import MomentTallyIOS
import SwiftUI

/// The entire Xcode app target: everything real lives in the package
/// (Sources/MomentTallyIOS and below), which this file can only reach
/// through that target's three `public` symbols — `package`-access symbols
/// stop at the package boundary, and SwiftPM derives -package-name from the
/// checkout directory, so the target can't portably join the boundary via
/// SWIFT_PACKAGE_NAME. The Mac twin is Sources/MomentTally/App.swift.
@main
struct MomentTallyApp: App {
    init() {
        BrandFonts.register()
        // Before any scene: a Live Activity's Stop button can launch the
        // app in the background, with no scene at all (#374).
        IOSAppLaunch.configure()
    }

    var body: some Scene {
        WindowGroup {
            MomentTallyRootView()
        }
    }
}

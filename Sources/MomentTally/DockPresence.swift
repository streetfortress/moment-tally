import AppKit
import Foundation
import Observation
import MomentTallyKit

/// Where the Mac app shows itself (#284): the activation policy, driven by
/// a Settings choice and by which windows are open.
///
/// The app launches as an agent (`LSUIElement` in Info.plist, `.accessory`
/// at launch): a menu-bar item, no Dock tile, no ⌘-Tab entry, no app menu.
/// That suits the popover, but the main window is a document-class window
/// now (#165), and without a Dock tile there is no way back to it by
/// keyboard once another app is in front. `setActivationPolicy` is a
/// runtime switch — the app flips between `.accessory` and `.regular`
/// without a relaunch — so the window managers report their windows here
/// and the policy follows.
///
/// A per-Mac shell concern like Start at Login: no iOS analogue, so it lives
/// in `MacShell` beside `LoginItemModel`, not in `AppModel`. The choice is
/// stored in the app's defaults suite, which in a demo is the scratch suite
/// wiped per launch (so a capture never lands in real preferences). The
/// suite arrives with `attach(defaults:)` from the scene's launch hook: the
/// model is a `@State` of the App struct, which SwiftUI builds more than
/// once, so nothing taken from `App.init` is the live instance.
enum DockPresence: String, CaseIterable, Identifiable {
    /// The default: Dock tile and app menu while the main or onboarding
    /// window is open, menu bar only when the last one closes. The usual
    /// menu-bar-app-with-a-window pattern (Alfred, Bartender).
    case whileWindowOpen
    /// Always a regular app: Dock tile from launch, ⌘-Tab at all times.
    case always
    /// The pre-#284 behaviour: never in the Dock, windows or not.
    case menuBarOnly

    var id: Self { self }
}

@MainActor
@Observable
final class DockPresenceModel {
    private static let key = "dockPresence"

    /// Nil until `attach(defaults:)`; before that the choice is the default
    /// and nothing is stored.
    @ObservationIgnored private var defaults: UserDefaults?

    /// The Settings choice. Setting it stores and applies at once.
    var presence: DockPresence = .whileWindowOpen {
        didSet {
            defaults?.set(presence.rawValue, forKey: Self.key)
            apply()
        }
    }

    /// The regular windows currently open: the main window and the
    /// onboarding window. Identity, not a count, so a `show()` on a window
    /// that is already up (the main window is reused) cannot double-register.
    @ObservationIgnored private var openWindows = Set<ObjectIdentifier>()

    /// Take the app's defaults suite, read the stored choice and apply it.
    /// Called once, from the scene's launch hook, with the live model's
    /// suite.
    func attach(defaults: UserDefaults) {
        self.defaults = defaults
        presence = defaults.string(forKey: Self.key).flatMap(DockPresence.init) ?? .whileWindowOpen
    }

    /// Whether any regular window is open. The main window exists for the
    /// app's lifetime once made, so visibility is what the managers report,
    /// not what `NSApp.windows` holds.
    var hasOpenWindow: Bool { !openWindows.isEmpty }

    /// A window manager is about to show a regular window. Call it *before*
    /// `NSApp.activate`: flipping to `.regular` after activation can leave
    /// the menu bar undrawn until the app deactivates and comes back.
    func windowWillShow(_ window: NSWindow) {
        openWindows.insert(ObjectIdentifier(window))
        apply()
    }

    /// From the manager's `windowWillClose`. Dropping to `.accessory`
    /// deactivates the app, which is what an agent does when its last
    /// window goes — the colour-panel sweep (#142) runs in the same hook.
    func windowDidClose(_ window: NSWindow) {
        openWindows.remove(ObjectIdentifier(window))
        apply()
    }

    /// Set the policy the current state calls for. Idempotent: AppKit
    /// ignores a flip to the policy already in force, so calling it from
    /// every transition is cheap.
    func apply() {
        let wanted: NSApplication.ActivationPolicy
        switch presence {
        case .always: wanted = .regular
        case .menuBarOnly: wanted = .accessory
        case .whileWindowOpen: wanted = hasOpenWindow ? .regular : .accessory
        }
        // Before the app object exists there is nothing to flip;
        // `applicationDidFinishLaunching` applies the stored choice.
        guard let app = NSApp, app.activationPolicy() != wanted else { return }
        app.setActivationPolicy(wanted)
    }
}

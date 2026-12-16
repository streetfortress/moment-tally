import SwiftUI
import AppKit
import MomentTallyKit

/// The Mac shell's own observable models — auto-update and Start at Login
/// are app-shell concerns with no iOS analogue, so they live beside
/// `AppModel` rather than inside it (#124) and ride the environment into
/// every window (see also SettingsWindowManager.item).
@MainActor
enum MacShell {
    static let updater = UpdaterModel()
    static let loginItem = LoginItemModel()
    /// Where the app shows itself (#284). The scene's launch hook attaches
    /// the model's defaults suite, so a demo's choice lands in the scratch
    /// suite like every other demo preference.
    static let dockPresence = DockPresenceModel()
}

@main
struct MomentTallyApp: App {
    // An AppDelegate is the cleanest place to set the activation policy at
    // launch and to answer a Dock-tile click (#284).
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    // The single source of truth for the whole app. @State owns the @Observable
    // object; SwiftUI keeps it alive for the app's lifetime.
    @State private var model = AppModel()

    init() {
        // Licensed brand fonts ride in Contents/Resources/Fonts when the
        // build machine had the private checkout (see bundle-app.sh);
        // register them before any view resolves Brand.script.
        Brand.registerFonts()
    }

    var body: some Scene {
        MenuBarExtra {
            MenuContentView()
                .environment(model)
                .environment(MacShell.updater)
                .environment(MacShell.loginItem)
                .frame(width: 300)
        } label: {
            // The menu-bar label is reactive: when `activeTimer` changes (or the
            // per-second tick fires) this closure re-renders with the new elapsed
            // time. When idle we just show an icon.
            Group {
                if let label = model.menuBarLabel {
                    Text(label)
                } else {
                    Image(nsImage: Brand.menuBarIcon)
                }
            }
            // The label is the only view alive from launch (the popover exists
            // only while open), so it hosts the launch hook. `.task` fires
            // once the label appears, safely after the app finishes launching,
            // and `model` here is the live instance — SwiftUI builds the App
            // struct more than once, so `init` cannot hand it out (#284).
            .task {
                appDelegate.model = model
                MacShell.dockPresence.attach(defaults: model.defaults)
                OnboardingWindowManager.shared.showIfNeeded(model: model)
            }
        }
        .menuBarExtraStyle(.window) // a real SwiftUI panel, not a plain NSMenu
        // The main menu shows whenever the policy is .regular (#284). SwiftUI
        // builds the app, Edit, Window and Help menus itself; these fill the
        // holes a MenuBarExtra-only app leaves — no File › Close, a Help item
        // with no help book, no Settings… — and give ⌘W, ⌘, and Help a home.
        .commands {
            CommandGroup(replacing: .appSettings) {
                Button(String(localized: .appSettings)) {
                    SettingsWindowManager.shared.show(model: model, tab: .settings)
                }
                .keyboardShortcut(",")
            }
            // SwiftUI builds a File menu only when a command lands in it, and
            // then adds its own Close and Close All to this group — the
            // replacement keeps one Close, with ⌘W.
            CommandGroup(replacing: .saveItem) {
                Button(String(localized: .appClose)) {
                    // The popover is the key window while it is open; it has
                    // no close button and is not what ⌘W means.
                    if let window = NSApp.keyWindow, window.styleMask.contains(.closable) {
                        window.performClose(nil)
                    }
                }
                .keyboardShortcut("w")
            }
            CommandGroup(replacing: .help) {
                Button(String(localized: .appMomentTallyHelp)) {
                    SettingsWindowManager.shared.show(model: model, tab: .help)
                }
            }
        }

        // The settings window is a toolbar-style NSTabViewController (see
        // SettingsWindowManager), opened from the menu — not a SwiftUI scene,
        // so that it matches the native System-Settings look with per-section
        // toolbar icons.
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    /// The live model, from the scene's launch hook; the Dock-tile click
    /// and the ⌘-Tab return open the main window with it.
    weak var model: AppModel?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Info.plist's LSUIElement makes the launch an agent launch (no Dock
        // bounce); from here the policy follows the Settings choice and the
        // open windows (#284). The stored choice applies a moment later,
        // when the scene's launch hook attaches the defaults suite.
        MacShell.dockPresence.apply()
        // A bare `swift build` executable has no bundle, so its Dock tile
        // would be the generic executable icon; the bundled app gets its
        // icon from Info.plist and needs nothing here.
        if Bundle.main.bundleURL.pathExtension != "app", let icon = Brand.appIcon {
            NSApp.applicationIconImage = icon
        }
    }

    /// A Dock-tile click with no window up opens the launcher, rather than
    /// AppKit's default (an untitled document we don't have). The
    /// `hasVisibleWindows` flag is no use here: the status item's own
    /// window counts, so it reads true with nothing of ours open; the
    /// model's set of regular windows is the real answer. With a window up,
    /// AppKit's own handling fronts it.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        guard !MacShell.dockPresence.hasOpenWindow else { return true }
        openLauncher()
        return false
    }

    /// ⌘-Tab activates the app without a reopen event, so an activation
    /// with nothing of ours open gets the same answer as the Dock click.
    /// The app's own `activate` on the way to showing a window has already
    /// registered that window, so it passes through; the popover, when it
    /// is what the user is looking at, is the key window and also passes.
    func applicationDidBecomeActive(_ notification: Notification) {
        guard !MacShell.dockPresence.hasOpenWindow, NSApp.keyWindow == nil else { return }
        openLauncher()
    }

    @MainActor private func openLauncher() {
        guard let model else { return }
        SettingsWindowManager.shared.show(model: model, tab: .launcher)
    }
}

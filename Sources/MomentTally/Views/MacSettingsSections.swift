import SwiftUI
import MomentTallyKit

/// The Mac shell's own settings sections — the Dock (#284), Start at Login
/// (#169) and Sparkle (#46) — passed into the kit's `GeneralSettingsView`
/// as trailing content: their models are shell types the kit cannot see,
/// and none of the three has an iOS analogue (#125).
struct MacSettingsSections: View {
    @Environment(UpdaterModel.self) private var appUpdater
    @Environment(LoginItemModel.self) private var appLoginItem
    @Environment(DockPresenceModel.self) private var appDockPresence

    var body: some View {
        // Where the app shows itself (#284). Applies at once: the activation
        // policy is a runtime switch, no relaunch.
        @Bindable var dockPresence = appDockPresence
        Section(String(localized: .settingsDock)) {
            Picker(String(localized: .settingsShowMomentTallyIn), selection: $dockPresence.presence) {
                Text(.settingsDockWhileAWindowIsOpen).tag(DockPresence.whileWindowOpen)
                Text(.settingsDockAndMenuBar).tag(DockPresence.always)
                Text(.settingsMenuBarOnly).tag(DockPresence.menuBarOnly)
            }
            Text(dockPresenceCaption)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        // Start at Login (#169). Absent from dev builds and demos, where
        // there is no bundle to register — see LoginItemModel.
        if appLoginItem.isAvailable {
            @Bindable var loginItem = appLoginItem
            Section(String(localized: .settingsLogin)) {
                Toggle(String(localized: .settingsStartMomentTallyAt), isOn: $loginItem.startsAtLogin)
                if loginItem.requiresApproval {
                    // Switched off behind the app's back — only System
                    // Settings can turn it back on.
                    HStack {
                        Text(.settingsSwitchedOffInSystem)
                            .font(.caption)
                            .foregroundStyle(.orange)
                        Spacer()
                        Button(String(localized: .settingsOpenLoginItems)) { loginItem.openSystemSettings() }
                    }
                } else {
                    Text(.settingsOpensMomentTallyIn)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                if let error = loginItem.lastError {
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(.red)
                        .lineLimit(3)
                }
            }
        }
        // Sparkle (#46). Absent from dev builds and demos, where there is no
        // updater to configure.
        if appUpdater.isAvailable {
            @Bindable var updater = appUpdater
            Section(String(localized: .settingsUpdates)) {
                Toggle(String(localized: .settingsCheckForUpdatesIn),
                       isOn: $updater.automaticallyChecksForUpdates)
                Text(.settingsChecksAboutOnceA)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    /// What the chosen presence means for the Dock tile and ⌘-Tab; the menu
    /// bar item is there in every mode.
    private var dockPresenceCaption: LocalizedStringResource {
        switch appDockPresence.presence {
        case .whileWindowOpen: .settingsTheDockTileAnd
        case .always: .settingsAlwaysInTheDock
        case .menuBarOnly: .settingsNeverInTheDock
        }
    }
}

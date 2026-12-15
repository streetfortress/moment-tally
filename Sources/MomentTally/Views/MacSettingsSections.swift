import SwiftUI
import MomentTallyKit

/// The Mac shell's own settings sections — Start at Login (#169) and Sparkle
/// (#46) — passed into the kit's `GeneralSettingsView` as trailing content:
/// their models are shell types the kit cannot see, and neither concern has
/// an iOS analogue (#125).
struct MacSettingsSections: View {
    @Environment(UpdaterModel.self) private var appUpdater
    @Environment(LoginItemModel.self) private var appLoginItem

    var body: some View {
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
}

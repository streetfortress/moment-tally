import SwiftUI
import MomentTallyCore
import UniformTypeIdentifiers
#if os(macOS)
import AppKit
#else
import UIKit
#endif

// The settings window itself (a toolbar-style NSTabViewController) is built in
// SettingsWindowManager. These are the individual section panes it hosts.

// MARK: - Settings (connection + behaviour)

/// Generic over the shell's own settings sections: Sparkle and Start at
/// Login are Mac-shell concerns whose types this module cannot see, so the
/// Mac window passes them in as trailing content (#125); iOS passes none.
package struct GeneralSettingsView<PlatformSections: View>: View {
    @Environment(AppModel.self) private var model
    private let platformSections: PlatformSections
    @State private var exportError: String?
    @State private var exportedTo: String?
    @State private var exportDocument: JSONExportDocument?
    @State private var showExporter = false

    package init(@ViewBuilder platformSections: () -> PlatformSections) {
        self.platformSections = platformSections()
    }

    package var body: some View {
        Form {
            #if os(iOS)
            iosSections
            #else
            macStorageSection
            // A demo must never reach a real server: no sync.
            if !model.isDemo {
                syncSection
            }
            menuAndTagSections
            #endif
        }
        .formStyle(.grouped)
        .fileExporter(isPresented: $showExporter, document: exportDocument,
                      contentType: .json, defaultFilename: exportFilename) { result in
            switch result {
            case .success(let url): exportedTo = url.lastPathComponent
            case .failure(let error): exportError = error.localizedDescription
            }
        }
    }

    #if os(macOS)
    /// The Mac window's Storage section: the path is useful there, where
    /// Finder can open it.
    private var macStorageSection: some View {
        Section("Storage") {
            // In demo mode the section is pinned to the demo store, and
            // this note is the mode's one visible indicator (kept out of
            // the popover so screenshots include it only deliberately).
            if model.isDemo {
                Label("Demo mode", systemImage: "sparkles")
                Text("Seeded sample data, regenerated on every demo launch. Your real database and settings are untouched — quit and relaunch without MOMENTTALLY_DEMO to get back to them.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                Text("Everything lives in a local database — no server, no account needed. Turn on iCloud sync below to share your data across your devices.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if let path = model.localDatabasePath {
                Text(path)
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
            HStack {
                Text("Save every moment, mark, color, and tally as a JSON file — an archive of the database above.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Export as JSON…", action: prepareExport)
            }
            exportStatusRows
        }
    }
    #endif

    /// The export's outcome, under the button that started it.
    @ViewBuilder
    private var exportStatusRows: some View {
        if let exportedTo {
            Label("Exported to \(exportedTo)", systemImage: "checkmark.circle.fill")
                .font(.caption)
                .foregroundStyle(.green)
        }
        if let exportError {
            Text(exportError)
                .font(.caption)
                .foregroundStyle(.red)
                .lineLimit(3)
        }
    }

    #if os(iOS)
    // MARK: iOS order (#345)

    /// The drawer, most-changed first: the switches people reach for, then
    /// sync and storage — compact, their prose in footers — then the Mac's
    /// menu-bar count, the shell's own sections, and About below the fold.
    @ViewBuilder
    private var iosSections: some View {
        marksSection
        calendarSection
        // A demo must never reach a real server: no sync.
        if !model.isDemo {
            iosSyncSection
        }
        iosStorageSection
        menuSection(header: "Mac Menu Bar")
        platformSections
        Section {
            NavigationLink {
                AboutView()
            } label: {
                Label("About Moment Tally", systemImage: "info.circle")
            }
        }
    }

    /// iCloud sync in a few short rows, each action a row of its own and
    /// the prose in the footer.
    @ViewBuilder
    private var iosSyncSection: some View {
        if let cloud = model.cloudSync {
            Section {
                LabeledContent("Status") {
                    syncStatusLabel(cloud.status, lastSyncedAt: cloud.lastSyncedAt,
                                    offlineText: "Offline")
                }
                if case .error(let message) = cloud.status {
                    Text(message)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(3)
                }
                Button("Sync Now") { Task { await cloud.syncNow() } }
                    .disabled(cloud.status == .syncing)
                Button("Turn Off iCloud Sync", role: .destructive) {
                    model.disconnectCloudKit()
                }
            } header: {
                Text("iCloud Sync")
            } footer: {
                Text("Moments, mark keys and colors, tallies, and some settings sync through your iCloud account, end-to-end encrypted. Changes made offline sync when iCloud is reachable.")
            }
        } else if BuildEntitlements.cloudKitAvailable {
            Section {
                Button {
                    Task { await model.connectCloudKit() }
                } label: {
                    HStack {
                        Text("Use iCloud")
                        Spacer()
                        if model.isConnectingSync {
                            ProgressView()
                        }
                    }
                }
                .disabled(model.isConnectingSync)
                if let error = model.syncConnectError {
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(.red)
                        .lineLimit(3)
                }
            } header: {
                Text("iCloud Sync")
            } footer: {
                Text("Sync across your devices with iCloud: no account setup, end-to-end encrypted. Everything keeps working offline.")
            }
        }
    }

    /// Export first (#345): the one Storage action a phone can use. The
    /// database path is no use on a device the user cannot browse, so it
    /// folds behind a disclosure for support questions.
    private var iosStorageSection: some View {
        Section {
            if model.isDemo {
                Label("Demo mode — seeded sample data, regenerated on every launch", systemImage: "sparkles")
                    .font(.callout)
            }
            Button("Export as JSON…", systemImage: "square.and.arrow.up", action: prepareExport)
            exportStatusRows
            if let path = model.localDatabasePath {
                DisclosureGroup("Database Location") {
                    Text(path)
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }
            }
        } header: {
            Text("Storage")
        } footer: {
            Text("Everything lives in a database on this device. Export saves every moment, mark, color, and tally as one JSON file.")
        }
    }
    #endif

    // MARK: Sync (#33 self-hosted, #121 iCloud)

    /// iCloud sync: status once it's on, the switch when it's off.
    @ViewBuilder
    private var syncSection: some View {
        Section("Sync") {
            if let cloud = model.cloudSync {
                LabeledContent("Service", value: "iCloud")
                LabeledContent("Status") {
                    syncStatusLabel(cloud.status, lastSyncedAt: cloud.lastSyncedAt,
                                    offlineText: "Offline — changes will sync when iCloud is reachable")
                }
                if case .error(let message) = cloud.status {
                    Text(message)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(3)
                }
                HStack {
                    Button("Sync now") { Task { await cloud.syncNow() } }
                        .disabled(cloud.status == .syncing)
                    Spacer()
                    Button("Turn Off iCloud Sync", role: .destructive) {
                        model.disconnectCloudKit()
                    }
                }
                Text("Everything syncs through your iCloud account: moments, mark keys and colors, tallies, and the settings below. End-to-end encrypted — neither Apple nor Street Fortress can read your data.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else if BuildEntitlements.cloudKitAvailable {
                HStack {
                    Text("Sync across your devices with iCloud — no account setup, end-to-end encrypted. Everything keeps working offline; changes sync in the background.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    if model.isConnectingSync {
                        ProgressView().controlSize(.small)
                    }
                    Button("Use iCloud") { Task { await model.connectCloudKit() } }
                        .disabled(model.isConnectingSync)
                }
                if let error = model.syncConnectError {
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(.red)
                        .lineLimit(3)
                }
            } else {
                Text("iCloud sync isn't available in this build.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder
    private func syncStatusLabel(_ status: SyncStatus, lastSyncedAt: Date?,
                                 offlineText: String) -> some View {
        switch status {
        case .syncing:
            HStack(spacing: 6) {
                ProgressView().controlSize(.small)
                Text("Syncing…")
            }
        case .idle:
            // The time of the last sync, kept current while the screen
            // is open — it had no refresh and stayed at its first text.
            TimelineView(.periodic(from: .now, by: 30)) { context in
                statusLine(lastSyncedText(lastSyncedAt, now: context.date),
                           systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
            }
        case .error:
            statusLine(offlineText, systemImage: "exclamationmark.arrow.circlepath")
                .foregroundStyle(.orange)
        }
    }

    /// Icon and text side by side, as a `Label` draws them — but not a
    /// `Label`. As the value of a `LabeledContent` in an iOS form, a
    /// `Label` made the row several times its height: the empty space
    /// under Status in #356 (reproduced with a Label alone; a Text, or a
    /// TimelineView, kept the row its normal height).
    private func statusLine(_ text: String, systemImage: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: systemImage)
            Text(text)
        }
        .accessibilityElement(children: .combine)
    }

    /// When the last sync finished — a point in time, not a duration
    /// (#356). The formatter phrased a sync that had just finished as
    /// "in 0s", which read as "the sync took no time". Under a minute
    /// says "just now"; a date a hair ahead of `now` never reads "in".
    private func lastSyncedText(_ date: Date?, now: Date) -> String {
        guard let date else { return "Connected" }
        if now.timeIntervalSince(date) < 60 { return "Synced just now" }
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .abbreviated
        return "Synced \(formatter.localizedString(for: min(date, now), relativeTo: now))"
    }

    /// The Mac window's order, unchanged by the iOS one (#345).
    @ViewBuilder
    private var menuAndTagSections: some View {
        menuSection(header: "Menu")
        marksSection
        calendarSection
        platformSections
    }

    /// The popover's quick-start count. Only the Mac's menu bar reads it,
    /// but it syncs, so iOS keeps it under a header that says whose it is.
    private func menuSection(header: LocalizedStringKey) -> some View {
        @Bindable var model = model
        return Section(header) {
            // A plain numeric field with its own stepper, like the log
            // editor's time fields. Typed values are clamped on commit.
            let limit = Binding(
                get: { model.menuTagSetLimit },
                set: { model.menuTagSetLimit = max(0, min(99, $0)) })
            LabeledContent("Quick-start tallies") {
                HStack(spacing: 2) {
                    TextField("", value: limit, format: .number)
                        .multilineTextAlignment(.trailing)
                        .frame(width: 40)
                    Stepper("", value: limit, in: 0...99)
                        .labelsHidden()
                }
            }
            Text("How many tallies the popover lists (0 shows all), in the order from the Tallies tab — drag to reorder there. The rest stay a click away behind a “more…” row.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var marksSection: some View {
        @Bindable var model = model
        return Section("Marks") {
            Toggle("Color marks by value", isOn: $model.colorTagsByValue)
            Text("Pick a color per key: value pair, so e.g. recipe: sourdough and recipe: focaccia look different. Pairs without an override keep their key color.")
                .font(.caption)
                .foregroundStyle(.secondary)
            Toggle("Show keys on quick label chips", isOn: $model.showQuickLabelKeys)
            Text("Chips in the menu and on Launcher cards read “+type: review” instead of “+review” — handy when a tally’s quick labels span several keys.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    /// The Calendar's month cards (#304): the top tally set's icon per day.
    /// History's remainder (#359) sits above it.
    @ViewBuilder
    private var calendarSection: some View {
        @Bindable var history = model.history
        Section("History") {
            Toggle("Show unmarked time", isOn: $history.showsUnmarkedTime)
            Text("Each breakdown ends with the time its key can’t place, like “no client”, so the chart adds up to the whole range and missed time stands out. Turn off to chart only the time that carries the key.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        Section("Calendar") {
            Toggle("Top day icons", isOn: $history.calendarSetup.showDayIcons)
            Text("Each day card in the month view carries the icon of the tally that took the most time that day. Turn off if a month reads cluttered.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    // MARK: Export to JSON (#57)

    /// Snapshot the store, then hand the bytes to `fileExporter` — the one
    /// cross-platform save flow (#125 retired the Mac's NSSavePanel for it).
    /// The read is synchronous and single-file, so snapshotting before the
    /// picker appears is fine and surfaces store errors immediately.
    private func prepareExport() {
        exportedTo = nil
        exportError = nil
        do {
            exportDocument = JSONExportDocument(data: try model.exportJSON())
            showExporter = true
        } catch {
            exportError = error.localizedDescription
        }
    }

    private var exportFilename: String {
        "Moment Tally Export \(exportFilenameDate.string(from: Date()))"
    }

}

extension GeneralSettingsView where PlatformSections == EmptyView {
    /// The no-platform-sections case (iOS): nothing to append to the form.
    package init() {
        self.init { EmptyView() }
    }
}

/// The default export filename's date stamp — the user's calendar day, safe
/// in a filename (no colons or slashes). File-scope: generic types can't
/// hold static stored properties.
private let exportFilenameDate: DateFormatter = {
    let formatter = DateFormatter()
    formatter.dateFormat = "yyyy-MM-dd"
    return formatter
}()

// MARK: - Tallies

package struct TagSetsSettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var selection: TagSet.ID?
    @State private var pendingDelete: TagSet?
    /// iOS: the pushed detail (the Mac shows a sidebar + detail split).
    @State private var path: [TagSet.ID] = []

    package init() {}

    package var body: some View {
        platformBody
            // Pre-select a set so the editor is populated on open: one handed
            // over from another surface (Log ＋ / Launcher ＋ card) wins,
            // otherwise the first set (Mac; iOS pushes only on hand-over).
            .onAppear { consumePendingSelection() }
            .onChange(of: model.pendingTagSetSelection) { consumePendingSelection() }
            .confirmationDialog(
                "Delete “\(pendingDelete.map { $0.name.isEmpty ? "Untitled" : $0.name } ?? "")”?",
                isPresented: Binding(
                    get: { pendingDelete != nil },
                    set: { if !$0 { pendingDelete = nil } }
                )
            ) {
                Button("Delete", role: .destructive) {
                    if let set = pendingDelete {
                        model.tagSets.removeAll { $0.id == set.id }
                    }
                }
            } message: {
                Text("This will remove the tally. Existing moment marks will be unaffected.")
            }
    }

    /// Deleting an empty set loses nothing, so it skips the dialog; a set
    /// with labels asks first on the Mac (#106), where − and ⌫ delete in
    /// one step. iOS never asks (#361): the swipe, then its Delete button,
    /// is already the confirmation, and a third step read as nagging.
    private func requestDelete(_ set: TagSet) {
        #if os(iOS)
        model.tagSets.removeAll { $0.id == set.id }
        #else
        if set.tags.isEmpty {
            #if os(macOS)
            // A fresh set's Name field is still focused when the ⌫ arrives
            // (#265): end that edit before the array shrinks, or AppKit
            // commits it into the deleted set's binding during teardown.
            NSApp.keyWindow?.makeFirstResponder(nil)
            #endif
            model.tagSets.removeAll { $0.id == set.id }
        } else {
            pendingDelete = set
        }
        #endif
    }

    /// A binding to the set with this id, resolved by id on every access.
    /// The detail view can outlive its set by a beat — a focused text field
    /// commits its edit during teardown after a delete (#265) — so a binding
    /// through an index captured at body time traps (or, worse, lands the
    /// write on whichever set slid into that index). Late reads fall back to
    /// the body-time snapshot; late writes are dropped.
    private func tagSetBinding(for set: TagSet) -> Binding<TagSet> {
        let model = model
        return Binding(
            get: { model.tagSets.first { $0.id == set.id } ?? set },
            set: { updated in
                if let index = model.tagSets.firstIndex(where: { $0.id == set.id }) {
                    model.tagSets[index] = updated
                }
            }
        )
    }

    private func consumePendingSelection() {
        #if os(macOS)
        if let pending = model.pendingTagSetSelection {
            selection = pending
            model.pendingTagSetSelection = nil
        } else if selection == nil {
            selection = model.tagSets.first?.id
        }
        #else
        if let pending = model.pendingTagSetSelection {
            path = [pending]
            model.pendingTagSetSelection = nil
        }
        #endif
    }

    @ViewBuilder
    private var platformBody: some View {
        #if os(macOS)
        splitView
        #else
        iosBody
        #endif
    }

    #if os(iOS)
    /// The list-and-push shape (#125): rows reorder with the standard edit
    /// mode (order matters — the popover and home grid read the first N),
    /// swipe deletes, ＋ creates and pushes via the same
    /// `pendingTagSetSelection` hand-over the Mac surfaces use.
    private var iosBody: some View {
        @Bindable var model = model
        return NavigationStack(path: $path) {
            List {
                Section {
                    ForEach(model.tagSets) { set in
                        NavigationLink(value: set.id) {
                            HStack(spacing: 12) {
                                LauncherTileIcon(set: set, size: 28)
                                Text(set.name.isEmpty ? "Untitled" : set.name)
                            }
                        }
                        // The swipe only reveals Delete; the tap on it
                        // deletes (#361), as in Mail and Notes. A row's own
                        // actions replace the full-swipe default that
                        // `onDelete` brings; `onDelete` stays for Edit
                        // mode's red minus.
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            Button("Delete", systemImage: "trash", role: .destructive) {
                                requestDelete(set)
                            }
                        }
                    }
                    .onDelete { offsets in
                        if let index = offsets.first {
                            requestDelete(model.tagSets[index])
                        }
                    }
                    .onMove { model.tagSets.move(fromOffsets: $0, toOffset: $1) }
                } footer: {
                    // What the dialog used to say, said before the swipe
                    // instead of after it (#361).
                    if !model.tagSets.isEmpty {
                        Text("Swipe a tally to delete it. Deleting removes only its Launcher card — recorded time keeps its marks.")
                    }
                }
            }
            .navigationTitle("Tallies")
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: TagSet.ID.self) { id in
                if let set = model.tagSets.first(where: { $0.id == id }) {
                    TagSetDetailView(tagSet: tagSetBinding(for: set))
                }
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { EditButton() }
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        model.newTagSet()
                    } label: {
                        Label("New Tally", systemImage: "plus")
                    }
                }
            }
        }
    }
    #endif

    #if os(macOS)
    private var splitView: some View {
        @Bindable var model = model
        return HSplitView {
            VStack(spacing: 0) {
                List(selection: $selection) {
                    ForEach(model.tagSets) { set in
                        Text(set.name.isEmpty ? "Untitled" : set.name)
                            .tag(set.id)
                    }
                    .onDelete { offsets in
                        if let index = offsets.first {
                            requestDelete(model.tagSets[index])
                        }
                    }
                    // Order matters: the popover shows the first N sets.
                    .onMove { model.tagSets.move(fromOffsets: $0, toOffset: $1) }
                }
                Divider()
                HStack {
                    Button {
                        // Selection arrives via pendingTagSetSelection — the
                        // same route the Launcher ＋ card and Log ＋ use.
                        model.newTagSet()
                    } label: { Image(systemName: "plus") }
                    Button {
                        if let selection,
                           let set = model.tagSets.first(where: { $0.id == selection }) {
                            requestDelete(set)
                        }
                    } label: { Image(systemName: "minus") }
                    .disabled(selection == nil)
                    Spacer()
                }
                .buttonStyle(.borderless)
                .padding(6)
            }
            .frame(width: 160)

            if let set = model.tagSets.first(where: { $0.id == selection }) {
                TagSetDetailView(tagSet: tagSetBinding(for: set))
            } else {
                VStack {
                    Spacer()
                    Text("Select or add a tally")
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                .frame(maxWidth: .infinity)
            }
        }
    }
    #endif
}

package struct TagSetDetailView: View {
    @Environment(AppModel.self) private var model
    @Binding package var tagSet: TagSet
    @FocusState private var nameFocused: Bool
    /// Key field to focus by row id — how the preview's "+" chip lands the
    /// cursor in the mark row it just added (#260).
    @FocusState private var focusedKeyRow: UUID?
    /// The row being drag-reordered — see RowReorder.swift.
    @State private var dragged: UUID?

    package init(tagSet: Binding<TagSet>) {
        self._tagSet = tagSet
    }

    package var body: some View {
        #if os(iOS)
        touchForm
        #else
        VStack(spacing: 0) {
            // The preview leads (#179): what the edits below add up to,
            // floating over the window background above the scrolling form.
            TagSetPreview(tagSet: $tagSet) {
                // The bare preview's "+" chip (#260): start the first
                // mark right here — new row, cursor in its key field.
                appendRow(to: $tagSet.tags)
            }
            editorForm
        }
        #endif
    }

    /// Append an empty mark row and put the cursor in its key field — the
    /// next keystroke types the key.
    private func appendRow(to rows: Binding<[TagRow]>) {
        let row = TagRow()
        rows.wrappedValue.append(row)
        // Next runloop turn, once the row's field exists to take it.
        Task { @MainActor in focusedKeyRow = row.id }
    }

    #if os(iOS)
    /// The phone and tablet form (Paper "iOS tally form", revised frame).
    /// The Mac's pinned preview took a third of a phone screen, and with
    /// the keyboard up it left one form row in view, so here the preview
    /// is the form's first row and scrolls away. It is the real Launcher
    /// card, opened (#255) when the tally has quick marks — the popover row
    /// beside it on the Mac previews a surface the phone does not have.
    /// Fields are plain in their rows, as in the span editor sheet; the
    /// card's look gathers in one section at the end.
    private var touchForm: some View {
        Form {
            Section {
                HStack(spacing: 16) {
                    Text("Name")
                    TextField("Name", text: $tagSet.name, prompt: Text("Untitled"))
                        .labelsHidden()
                        .focused($nameFocused)
                }
            } header: {
                // The preview rides in a header, not a row of its own
                // (#357): a row clips its content to the cell's large
                // rounded corners, which cut into the card's corners and
                // its open-card border.
                touchPreview
                    .textCase(nil)
                    .listRowInsets(EdgeInsets())
            }

            Section {
                ForEach($tagSet.tags) { $tag in
                    touchMarkRow($tag)
                }
                .onDelete { tagSet.tags.remove(atOffsets: $0) }
                .onMove { tagSet.tags.move(fromOffsets: $0, toOffset: $1) }
                Button("Add Mark", systemImage: "plus") {
                    appendRow(to: $tagSet.tags)
                }
            } header: {
                Text("Marks")
            } footer: {
                Text("Keys are lower-cased, and spaces become “-”. A new key is created the first time you use it. \(colorCaption)")
            }

            Section {
                ForEach(quickRows) { $tag in
                    touchMarkRow($tag)
                }
                .onDelete { quickRows.wrappedValue.remove(atOffsets: $0) }
                .onMove { quickRows.wrappedValue.move(fromOffsets: $0, toOffset: $1) }
                Button("Add Quick Mark", systemImage: "plus") {
                    appendRow(to: quickRows)
                }
            } header: {
                HStack {
                    Text("Quick marks")
                    Spacer()
                    quickMarksClipboardButtons
                }
            } footer: {
                Text("Tap this tally’s card in the Launcher to show its quick marks as chips. A chip starts the tally with that mark. If the tally has the same key, the quick mark’s value is used.")
            }

            Section {
                Toggle("Gradient", isOn: Binding(
                    get: { tagSet.gradient ?? true },
                    set: { tagSet.gradient = $0 }))
                // Always offered (#384): two tallies whose first marks share
                // a color need a way apart on the Launcher and in Live
                // Activities.
                LabeledContent("Color") {
                    CardColorPicker(tagSet: $tagSet)
                }
                SymbolPicker(selection: $tagSet.symbolName)
            } header: {
                Text("Card")
            } footer: {
                Text(tagSet.labels.isEmpty
                     ? "With no marks, the card uses this color. Card colors stay on this device."
                     : "The card takes its first mark’s color unless you pick one here. Touch and hold the swatch to go back. Card colors stay on this device.")
            }
        }
        // A freshly created set lands here unnamed: the cursor goes to the
        // empty Name field so typing the name is the next keystroke (#134).
        .onAppear { if tagSet.name.isEmpty { nameFocused = true } }
        .navigationTitle(tagSet.name.isEmpty ? "Untitled" : tagSet.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) { EditButton() }
        }
    }

    /// The card as the Launcher draws it: a single slot's width, or, when
    /// there are quick marks, opened — the quick-mark panel on its glass
    /// across two slots, over the card's own color and a little past its
    /// edges (#299) — so adding the first quick mark grows it the way a
    /// tap in the grid will.
    /// Inert: `isPreview` drops the card tap and the chips start nothing.
    @ViewBuilder
    private var touchPreview: some View {
        let opened = !model.quickLabels(for: tagSet).isEmpty
        let outset = QuickMarkPanel.outset
        ZStack {
            TagSetCard(set: tagSet, isPreview: true)
                .frame(maxHeight: .infinity)
                .padding(opened ? outset : 0)
            if opened {
                TagSetQuickMarks(set: tagSet) { _ in }
                    .padding(.horizontal, outset)
                    .frame(minHeight: 96 + outset * 2)
                    .quickMarkGlass(in: RoundedRectangle(
                        cornerRadius: QuickMarkPanel.radius))
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: opened ? .infinity : 180)
        .frame(maxWidth: .infinity)
        .animation(.snappy, value: opened)
        .padding(.vertical, 8)
    }

    /// One key: value row, the span editor sheet's anatomy: swatch, plain
    /// key field in a fixed lane, colon, value field taking the rest.
    private func touchMarkRow(_ tag: Binding<TagRow>) -> some View {
        HStack(spacing: 8) {
            TagColorPicker(key: tag.wrappedValue.key, value: tag.wrappedValue.value)
            TextField("key", text: tag.key)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .frame(width: LabelEditorStyle.keyFieldWidth)
                .focused($focusedKeyRow, equals: tag.wrappedValue.id)
                // The separator starts under the key, not under whichever
                // text the list picks (it took the value field).
                .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
            Text(":").foregroundStyle(.secondary)
            TextField("value", text: tag.value)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
        }
    }
    #endif

    private var quickMarksClipboardButtons: some View {
        HStack {
            Button("Copy") {
                model.quickLabelsClipboard = quickRows.wrappedValue
            }
            .disabled(quickRows.wrappedValue.isEmpty)
            Button("Paste") {
                if let rows = model.quickLabelsClipboard {
                    quickRows.wrappedValue = rows
                }
            }
            .disabled(model.quickLabelsClipboard == nil)
        }
        .buttonStyle(.borderless)
    }

    #if !os(iOS)
    private var editorForm: some View {
        Form {
            Section("Tally") {
                // "Untitled" matches the fallback shown wherever an unnamed
                // set is listed, so the placeholder tells the truth (#134).
                // An explicit label + hidden-label field, like the key/value
                // rows: the grouped Form right-justifies a *labelled*
                // TextField's text (multilineTextAlignment doesn't override
                // it), which hides a trailing space as it's typed (#175).
                HStack {
                    Text("Name")
                    TextField("Name", text: $tagSet.name, prompt: Text("Untitled"))
                        .textFieldStyle(.roundedBorder)
                        .labelsHidden()
                        .multilineTextAlignment(.leading)
                        .focused($nameFocused)
                }
            }
            Section("Marks") {
                ForEach($tagSet.tags) { $tag in
                    HStack(spacing: 6) {
                        #if os(macOS)
                        RowReorderGrip(tag: tag, dragged: $dragged)
                        #endif
                        TagColorPicker(key: tag.key, value: tag.value)
                        // labelsHidden + prompt: the grouped Form would
                        // otherwise render the titles as row labels — the
                        // editors use in-field hints instead.
                        TextField("key", text: $tag.key, prompt: Text("key"))
                            .textFieldStyle(.roundedBorder)
                            .labelsHidden()
                            .multilineTextAlignment(.leading)
                            .autocorrectionDisabled()
                            .frame(width: LabelEditorStyle.keyFieldWidth)
                            .focused($focusedKeyRow, equals: tag.id)
                        Text(":").foregroundStyle(.secondary)
                        TextField("value", text: $tag.value, prompt: Text("value"))
                            .textFieldStyle(.roundedBorder)
                            .labelsHidden()
                            .multilineTextAlignment(.leading)
                            .autocorrectionDisabled()
                        // iOS deletes by swipe and reorders in edit mode;
                        // the Mac keeps the per-row minus and drag grip.
                        #if os(macOS)
                        Button(role: .destructive) {
                            // Read the id before removeAll — reading the
                            // `tag` binding inside the predicate re-enters
                            // the array's exclusive access and traps.
                            let id = tag.id
                            tagSet.tags.removeAll { $0.id == id }
                        } label: {
                            Image(systemName: "minus.circle")
                        }
                        .buttonStyle(.borderless)
                        #endif
                    }
                    #if os(macOS)
                    .rowReorderDrop(tag, rows: $tagSet.tags, dragged: $dragged)
                    #endif
                }
                Button {
                    tagSet.tags.append(TagRow())
                } label: {
                    Label("Add Mark", systemImage: "plus")
                }
                .buttonStyle(.borderless)
                Text("Keys are lower-cased with spaces turned into “-”. Missing keys are created automatically.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(colorCaption)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            quickLabelsSection
            // Last deliberately: the card's look is cosmetic next to the
            // labels and quick labels that define what the set *does*.
            Section("Launcher card") {
                // The gradient toggle rides with the card preview above
                // (#260) — here it sat a whole form away from its effect.
                // The card color is always offered (#384), not only for a
                // set without marks: two tallies whose first marks share a
                // color need a way apart.
                LabeledContent("Color") {
                    CardColorPicker(tagSet: $tagSet)
                }
                SymbolPicker(selection: $tagSet.symbolName)
                Text(tagSet.labels.isEmpty
                     ? "With no marks, the card uses this color. Card colors are saved on this Mac."
                     : "The card takes its first mark’s color unless you pick one here. Right-click the swatch to go back. Card colors are saved on this Mac.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        // Added (or reordered, #155) rows otherwise leave Tab unreachable or
        // walking the old order — see KeyViewLoopRefresher.
        .refreshesKeyViewLoop(on: "\(tagSet.id)/\(tagSet.tags.map(\.id))/\(quickRows.wrappedValue.map(\.id))")
        // A freshly created set lands here unnamed: put the cursor in the
        // empty Name field so typing the name is the next keystroke (#134).
        // onChange too — the editor keeps its structural identity when the
        // sidebar selection moves, so onAppear alone misses set switches.
        .onAppear { if tagSet.name.isEmpty { nameFocused = true } }
        .onChange(of: tagSet.id) { if tagSet.name.isEmpty { nameFocused = true } }
    }

    /// This set's quick labels (#61): hovering the set in the popover or
    /// Launcher offers them as one-click chips that start the set plus that
    /// label. Copy/Paste spreads one list across sets without retyping —
    /// the clipboard lives on the model, so it survives switching sets.
    private var quickLabelsSection: some View {
        Section {
            ForEach(quickRows) { $tag in
                HStack(spacing: 6) {
                    #if os(macOS)
                    RowReorderGrip(tag: tag, dragged: $dragged)
                    #endif
                    TagColorPicker(key: tag.key, value: tag.value)
                    TextField("key", text: $tag.key, prompt: Text("key"))
                        .textFieldStyle(.roundedBorder)
                        .labelsHidden()
                        .multilineTextAlignment(.leading)
                        .autocorrectionDisabled()
                        .frame(width: LabelEditorStyle.keyFieldWidth)
                    Text(":").foregroundStyle(.secondary)
                    TextField("value", text: $tag.value, prompt: Text("value"))
                        .textFieldStyle(.roundedBorder)
                        .labelsHidden()
                        .multilineTextAlignment(.leading)
                        .autocorrectionDisabled()
                    #if os(macOS)
                    Button(role: .destructive) {
                        // Read the id before removeAll — reading the `tag`
                        // binding inside the predicate re-enters the array's
                        // exclusive access and traps.
                        let id = tag.id
                        quickRows.wrappedValue.removeAll { $0.id == id }
                    } label: {
                        Image(systemName: "minus.circle")
                    }
                    .buttonStyle(.borderless)
                    #endif
                }
                #if os(macOS)
                .rowReorderDrop(tag, rows: quickRows, dragged: $dragged)
                #endif
            }
            Button {
                quickRows.wrappedValue.append(TagRow())
            } label: {
                Label("Add Quick Mark", systemImage: "plus")
            }
            .buttonStyle(.borderless)
            Text("Offered as one-click chips when hovering this tally in the menu or Launcher: click one to start the tally plus that mark. If the tally already carries the same key, the quick mark’s value wins.")
                .font(.caption)
                .foregroundStyle(.secondary)
        } header: {
            HStack {
                Text("Quick marks")
                Spacer()
                quickMarksClipboardButtons
            }
        }
    }
    #endif

    /// The editable rows behind this set's quick labels — a binding into the
    /// model's per-set dictionary, so edits persist through its observer.
    private var quickRows: Binding<[TagRow]> {
        Binding(
            get: { model.quickLabels[tagSet.id.uuidString] ?? [] },
            set: { model.quickLabels[tagSet.id.uuidString] = $0 })
    }

    /// Key and value colors both live in the local database (and follow the
    /// user across devices once iCloud sync is on), so the story is just
    /// "per pair" vs "per key".
    private var colorCaption: String {
        #if os(iOS)
        model.colorTagsByValue
            ? "Colors belong to the key: value pair and override the key’s color. Touch and hold a swatch to go back to the key color."
            : "Colors belong to the key, so a new color here shows in every tally that uses it."
        #else
        model.colorTagsByValue
            ? "Colors are saved per key: value pair and override the key’s color. Right-click a swatch to go back to the key color."
            : "Colors are saved per mark key, so recoloring a key here also changes it in every other tally that uses it."
        #endif
    }
}

/// The swatch for a set's launcher card color. Binds straight to
/// `TagSet.colorHex` — a per-set, local-only color, unlike the shared tag
/// palette the other swatches edit. Unset, it shows (and the card takes)
/// the first mark's color, or accent for a set with no marks; once picked it
/// overrides that (#384). The context menu goes back. On iOS it is the app's
/// own chip and popover picker, like the mark swatches beside it; the Mac's
/// Settings window keeps the system well, as `TagColorPicker` does there.
private struct CardColorPicker: View {
    @Environment(AppModel.self) private var model
    @Binding var tagSet: TagSet

    private var selection: Binding<Color> {
        Binding(get: { model.cardTint(for: tagSet) },
                set: { tagSet.colorHex = $0.hexString })
    }

    private var resetTitle: String {
        tagSet.labels.isEmpty ? "Use accent color" : "Use mark color"
    }

    var body: some View {
        #if os(iOS)
        // The chip ends its row, so the popover opens to its left.
        PopoverColorSwatch(selection: selection, arrowEdge: .trailing) {
            resetButton
        }
        #else
        ColorPicker("", selection: selection, supportsOpacity: false)
            .labelsHidden()
            .contextMenu { resetButton }
            .help("Launcher card color")
        #endif
    }

    private var resetButton: some View {
        Button(resetTitle) { tagSet.colorHex = nil }
            .disabled(tagSet.colorHex == nil)
    }
}

/// A curated SF Symbols grid for the launcher-card icon — deliberately not a
/// full symbol browser — plus a free-text field for any other SF Symbols name
/// (issue #65). `nil` selection renders (and highlights) the default "tag"
/// symbol.
private struct SymbolPicker: View {
    @Binding var selection: String?

    private static let choices = [
        TagSet.markSymbol,
        "tag", "laptopcomputer", "terminal", "hammer", "wrench.and.screwdriver",
        "doc.text", "book", "graduationcap", "brain", "lightbulb",
        "person.2", "phone", "envelope", "bubble.left.and.bubble.right", "calendar",
        "cup.and.saucer", "fork.knife", "figure.walk", "figure.run", "bed.double",
        "house", "car", "cart", "globe", "leaf",
        "gamecontroller", "music.note", "paintbrush", "camera", "shippingbox",
    ]

    /// A pointer can hit 28 pt; a finger needs the 44 pt touch target. The
    /// tighter phone gap keeps seven tiles across an iPhone form row.
    #if os(iOS)
    private static let tile: CGFloat = 44
    private static let column: CGFloat = 44
    private static let gap: CGFloat = 2
    private static let glyph: CGFloat = 20
    private static let corner: CGFloat = 10
    #else
    private static let tile: CGFloat = 28
    private static let column: CGFloat = 32
    private static let gap: CGFloat = 4
    private static let glyph: CGFloat = 15
    private static let corner: CGFloat = 6
    #endif

    /// On the phone the grid and the name field are two form rows (the
    /// Form splits a multi-view body into rows); the Mac keeps one block.
    @ViewBuilder
    var body: some View {
        #if os(iOS)
        grid
            .padding(.vertical, 4)
        nameField
        #else
        VStack(alignment: .leading, spacing: 6) {
            grid
            nameField
        }
        .padding(.vertical, 2)
        #endif
    }

    private var grid: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: Self.column),
                                     spacing: Self.gap)],
                  spacing: Self.gap) {
            ForEach(Self.choices, id: \.self) { symbol in
                let selected = symbol == (selection ?? TagSet.markSymbol)
                Button {
                    selection = symbol
                } label: {
                    Group {
                        if symbol == TagSet.markSymbol {
                            // Not a real symbol: VoiceOver would otherwise
                            // read its reserved name.
                            TallyMarkIcon(size: Self.glyph, inset: Brand.symbolInset)
                                .accessibilityLabel("Tally mark")
                        } else {
                            Image(systemName: symbol)
                                #if os(iOS)
                                .font(.system(size: Self.glyph))
                                #endif
                        }
                    }
                        .frame(width: Self.tile, height: Self.tile)
                        .background(
                            RoundedRectangle(cornerRadius: Self.corner)
                                .fill(selected ? Color.accentColor.opacity(0.25) : .clear))
                        .overlay(
                            RoundedRectangle(cornerRadius: Self.corner)
                                .strokeBorder(selected ? Color.accentColor : .clear))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .accessibilityAddTraits(selected ? .isSelected : [])
                .help(symbol)
            }
        }
    }

    private var nameField: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 4) {
                #if os(iOS)
                Text("Other")
                    .padding(.trailing, 12)
                TextField("Symbol name", text: typedName, prompt: Text("SF Symbol name"))
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                #else
                TextField("Symbol name", text: typedName, prompt: Text("SF Symbol name"))
                    .textFieldStyle(.roundedBorder)
                    .autocorrectionDisabled()
                #endif
                if !selectionResolves {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.yellow)
                        .help("No SF Symbol with this name")
                }
            }
            if !selectionResolves {
                Text("Not a known SF Symbols name — the launcher card will show no icon until it is corrected.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    /// Mirrors `selection` so a click on a grid tile fills the field and a
    /// typed name drives the same binding a click does (an exact match of a
    /// curated symbol therefore highlights its tile). Empty means "use the
    /// default", i.e. `nil`.
    private var typedName: Binding<String> {
        Binding(
            get: { selection ?? "" },
            set: {
                let trimmed = $0.trimmingCharacters(in: .whitespaces)
                selection = trimmed.isEmpty ? nil : trimmed
            })
    }

    /// SF Symbols names are easy to mistype, so resolve the current one and
    /// flag it inline when it isn't real (also covers bad names that synced
    /// in from elsewhere). `nil` falls back to the brand mark. So does the
    /// reserved mark name, which is deliberately not a real symbol and would
    /// otherwise be flagged as the very typo this is looking for.
    private var selectionResolves: Bool {
        guard let name = selection, name != TagSet.markSymbol else { return true }
        #if os(macOS)
        return NSImage(systemSymbolName: name, accessibilityDescription: nil) != nil
        #else
        return UIImage(systemName: name) != nil
        #endif
    }
}

/// The export payload as a `FileDocument`, so both platforms share
/// `fileExporter` for Save-as-JSON (#57/#125). Write-only in practice —
/// reading exists to satisfy the protocol (and round-trips the bytes).
package struct JSONExportDocument: FileDocument {
    package static let readableContentTypes: [UTType] = [.json]
    package let data: Data

    package init(data: Data) {
        self.data = data
    }

    package init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
    }

    package func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

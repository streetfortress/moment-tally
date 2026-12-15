#if os(iOS)
import SwiftUI
import MomentTallyCore
import MomentTallyKit

/// The iOS app's root: compact width gets the #124 TabView (launcher
/// first, parity views on the remaining tabs); regular width gets the
/// #126 split layout (launcher column + collapsible Log pane, with
/// Calendar and History as full-canvas sections). Renders the process's
/// one `AppModel` (`IOSAppSession`), exactly like the Mac's
/// `MomentTallyApp`.
///
/// The regular arrangement persists per scene (#126): what the canvas
/// shows and whether the Log pane is collapsed.
public struct MomentTallyRootView: View {
    @State private var model = IOSAppSession.model
    @State private var selection: Pane = .launcher
    @State private var sheet: SheetRoute?
    /// The History tab's stack: Marks (the review) pushes onto it (#69 on
    /// iOS), so ⋯ → Marks can land there from anywhere.
    @State private var historyPath: [MarksRoute] = []
    /// The moment `editSpan` asked for, edited in a sheet over any tab or
    /// pane.
    @State private var momentEdit: MomentEditRequest?
    /// A section sheet asked for from inside the moment sheet (Save as New
    /// Tally → Tallies). One view presents one sheet at a time, so it waits
    /// for the moment sheet to finish dismissing.
    @State private var sheetAfterMomentEdit: SheetRoute?
    /// The first-run onboarding (#93 on iOS), full screen over everything.
    @State private var showsOnboarding = false
    /// A replay from Help (#192), presented over the Help sheet.
    @State private var replayingTour = false
    /// The first-run sequence rerun from Settings, over the Settings sheet.
    @State private var rerunningOnboarding = false
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.scenePhase) private var scenePhase
    @SceneStorage("regular.paneCollapsed") private var paneCollapsed = false
    @SceneStorage("regular.canvas") private var canvas: RegularCanvas = .launcher

    private enum Pane: Hashable {
        case launcher, log, calendar, history
    }

    /// Sections with no tab of their own: they present as sheets over
    /// whichever tab is up (#125).
    private enum SheetRoute: String, Identifiable {
        case tagSets, help, settings
        var id: String { rawValue }

        var title: String {
            switch self {
            case .tagSets: "Tallies"
            case .help: "Help"
            case .settings: "Settings"
            }
        }
    }

    public init() {}

    public var body: some View {
        Group {
            if horizontalSizeClass == .regular {
                IPadSplitRoot(canvas: $canvas, paneCollapsed: $paneCollapsed)
            } else {
                tabView
            }
        }
        .environment(model)
        .environment(\.openAppSection, OpenAppSectionAction { tab in
            open(tab)
        })
        .environment(\.editSpan, EditSpanAction { span in
            // A running editor needs the shared session in place before it
            // renders, or it collapses itself — the same synchronous claim
            // the Log hand-off makes.
            if span.isRunning { model.claimEditingNow(span) }
            momentEdit = MomentEditRequest(span: span)
        })
        // `item:`, not a flag beside a stored span: a sheet closure that
        // reads state the body doesn't gets a stale capture — the first
        // try presented an empty sheet.
        .sheet(item: $momentEdit, onDismiss: {
            if let next = sheetAfterMomentEdit {
                sheetAfterMomentEdit = nil
                sheet = next
            }
        }) { request in
            IOSMomentEditorSheet(span: request.span)
                .environment(model)
                // Sheet content doesn't see the root's action; without it
                // the default no-op swallows Save as New Tally → Tallies.
                // `open` closes this sheet first (see `present`).
                .environment(\.openAppSection, OpenAppSectionAction { tab in
                    open(tab)
                })
        }
        // iOS has no long-lived background process (#317): the only sync
        // triggers are the launch kick and the 60 s loop while
        // foregrounded, so an edit made on the Mac while the phone slept
        // is stale until the next tick. Pull on every return to the
        // foreground; pushes (#243) are the latency optimization on top,
        // never the floor. A no-op when sync is off (cloudSync is nil).
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active else { return }
            model.cloudSync?.kick(after: 0)
            // The system may have ended the Live Activity at its 8-hour
            // cap, or a synced span may have started while the app slept
            // (#374): the foreground is where a new one can start.
            IOSAppSession.liveActivities.reconcile()
        }
        // Once per install, like the Mac's welcome window: finishing or
        // skipping both count as seen. MOMENTTALLY_ONBOARDING=1 forces it,
        // as on the Mac, for development and screenshots.
        .task {
            let forced = ProcessInfo.processInfo.environment["MOMENTTALLY_ONBOARDING"] == "1"
            if forced || !model.hasCompletedOnboarding { showsOnboarding = true }
        }
        .fullScreenCover(isPresented: $showsOnboarding) {
            IOSOnboardingView {
                showsOnboarding = false
                finishOnboarding()
            }
            .environment(model)
        }
        .sheet(item: $sheet) { route in
            sheetContent(route)
                .environment(model)
                .environment(\.openAppSection, OpenAppSectionAction { tab in
                    // A section chosen from inside a sheet (Log ＋ → Tallies,
                    // Review → Log) lands on its tab/pane, not on top.
                    sheet = nil
                    open(tab)
                })
        }
    }

    private var tabView: some View {
        TabView(selection: $selection) {
            IOSLauncherHome()
                .tabItem { Label(String(localized: .rootLaunch), systemImage: "square.grid.2x2") }
                .tag(Pane.launcher)
            NavigationStack {
                LogView()
                    .navigationTitle(String(localized: .commonLog))
                    .navigationBarTitleDisplayMode(.inline)
            }
            .tabItem { Label(String(localized: .commonLog), systemImage: "list.bullet.rectangle") }
            .tag(Pane.log)
            NavigationStack {
                CalendarView()
                    .navigationTitle(String(localized: .rootCalendar))
                    .navigationBarTitleDisplayMode(.inline)
            }
            .tabItem { Label(String(localized: .rootCalendar), systemImage: "calendar") }
            .tag(Pane.calendar)
            NavigationStack(path: $historyPath) {
                HistoryChartsView()
                    .navigationTitle(String(localized: .rootHistory))
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .primaryAction) {
                            NavigationLink(value: MarksRoute.keys) {
                                Label(String(localized: .commonMarks), systemImage: "pencil.line")
                            }
                        }
                    }
                    .marksDestinations()
            }
            .tabItem { Label(String(localized: .rootHistory), systemImage: "chart.pie") }
            .tag(Pane.history)
        }
    }

    /// The sheet-presented sections. TagSetsSettingsView brings its own
    /// NavigationStack (it pushes the detail editor); the rest get one here
    /// with an explicit Done.
    @ViewBuilder
    private func sheetContent(_ route: SheetRoute) -> some View {
        switch route {
        case .tagSets:
            TagSetsSettingsView()
        case .help:
            NavigationStack {
                HelpView()
                    .navigationTitle(String(localized: .commonHelp))
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button(String(localized: .commonDone)) { sheet = nil }
                        }
                    }
            }
            // Help's "Learn Moment Tally" card. The replay covers the
            // Help sheet itself — a cover from the root can't present
            // while the sheet is up — and closing it returns to Help.
            .environment(\.replayTour) { replayingTour = true }
            .fullScreenCover(isPresented: $replayingTour) {
                IOSOnboardingView(replay: true) { replayingTour = false }
                    .environment(model)
            }
        case .settings:
            NavigationStack {
                GeneralSettingsView {
                    onboardingSection
                }
                .navigationTitle(String(localized: .commonSettings))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button(String(localized: .commonDone)) { sheet = nil }
                    }
                }
            }
            // The cover goes on the sheet, as Help's replay does: a cover
            // from the root can't present while the sheet is up.
            .fullScreenCover(isPresented: $rerunningOnboarding) {
                IOSOnboardingView {
                    rerunningOnboarding = false
                    sheet = nil
                    finishOnboarding()
                }
                .environment(model)
            }
        }
    }

    /// Settings' rerun of the first-run sequence — Welcome and a writable
    /// create page, unlike Help's read-only replay. For a second look at
    /// onboarding on a device without a reinstall.
    private var onboardingSection: some View {
        Section {
            Button(String(localized: .rootShowOnboardingAgain), systemImage: "sparkles.rectangle.stack") {
                rerunningOnboarding = true
            }
        } header: {
            Text(.rootOnboarding)
        } footer: {
            Text(.rootRunsTheFirstLaunch)
        }
    }

    /// Finishing or skipping both count as seen. Land on the launcher,
    /// where the tallies the create page just made are one-tap cards.
    private func finishOnboarding() {
        model.hasCompletedOnboarding = true
        open(.launcher)
    }

    /// The portable views' navigation seam — tabs/sheets in compact,
    /// panes/canvas/sheets in regular.
    private func open(_ tab: SettingsTab) {
        if horizontalSizeClass == .regular {
            switch tab {
            case .launcher:
                canvas = .launcher
            case .log:
                canvas = .launcher
                withAnimation(.snappy) { paneCollapsed = false }
            case .calendar:
                canvas = .calendar
            case .history:
                canvas = .history
            case .tagSets: present(.tagSets)
            case .review: canvas = .marks
            case .help: present(.help)
            case .settings: present(.settings)
            }
        } else {
            switch tab {
            case .launcher: selection = .launcher
            case .log: selection = .log
            case .calendar: selection = .calendar
            case .history: selection = .history
            case .tagSets: present(.tagSets)
            case .review:
                // Marks lives under History: the tab, then the screen.
                selection = .history
                historyPath = [.keys]
            case .help: present(.help)
            case .settings: present(.settings)
            }
        }
    }

    /// Show a section sheet, closing the moment sheet first if it is up.
    private func present(_ route: SheetRoute) {
        if momentEdit != nil {
            sheetAfterMomentEdit = route
            momentEdit = nil
        } else {
            sheet = route
        }
    }

}
#endif

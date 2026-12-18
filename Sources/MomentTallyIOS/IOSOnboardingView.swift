#if os(iOS)
import SwiftUI
import UIKit
import MomentTallyCore
import MomentTallyKit

/// The iOS first-run sequence, the twin of the Mac's `OnboardingView`
/// (#93): Welcome (optionally turn on iCloud sync) → the interactive
/// walkthrough of the mark model, whose create page makes the user's first
/// tallies → land on the launcher, where those tallies are one-tap cards.
/// A fresh install has no tallies at all (`LocalBackend`'s v1 migration
/// seeds none), so without this sequence the iOS app opens on an empty
/// launcher.
///
/// The story is the Mac's — the same `WalkthroughModel` week, smells, and
/// personas from the kit. The layout is the phone's: one full-screen pager
/// (swipe or Next), each page a vertical scroll, the side-by-side Mac
/// columns stacked. Hover reveals become always-visible, and the create
/// page's inline editor becomes a sheet.
///
/// A replay (#192, from Help) skips Welcome, makes the create page
/// read-only, and ends where it started.
struct IOSOnboardingView: View {
    var replay = false
    /// End onboarding — finished *or* skipped. The presenter dismisses and
    /// records it.
    var onFinish: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var walkthrough = WalkthroughModel()
    @State private var page: OnboardingPage
    /// The footer steps aside while a page's field has the keyboard up —
    /// otherwise it rides the keyboard and covers the field being typed in.
    @State private var keyboardShown = false

    init(replay: Bool = false, onFinish: @escaping () -> Void) {
        self.replay = replay
        self.onFinish = onFinish
        _page = State(initialValue: replay ? .marks : .welcome)
    }

    private var pages: [OnboardingPage] {
        replay ? OnboardingPage.tour : [.welcome] + OnboardingPage.tour
    }

    private var index: Int { pages.firstIndex(of: page) ?? 0 }
    private var isLast: Bool { index == pages.count - 1 }

    var body: some View {
        NavigationStack {
            TabView(selection: animatedPage) {
                ForEach(pages) { page in
                    content(for: page)
                        .tag(page)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if !keyboardShown { footer }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if index > 0 {
                    ToolbarItem(placement: .topBarLeading) {
                        Button(String(localized: .onboardingBack), systemImage: "chevron.backward", action: goBack)
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button(replay ? String(localized: .commonClose) : String(localized: .onboardingSkip), action: onFinish)
                }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in
            keyboardShown = true
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
            keyboardShown = false
        }
        // Healing a smell can strand the group-by picker on a key the
        // dataset no longer has (`proj` after healing drifting keys).
        .onChange(of: walkthrough.groupableKeys) { _, keys in
            if !keys.contains(walkthrough.groupKey) { walkthrough.groupKey = "project" }
        }
    }

    @ViewBuilder
    private func content(for page: OnboardingPage) -> some View {
        switch page {
        case .welcome: IOSWelcomePage()
        case .marks: IOSMarksPage(walkthrough: walkthrough)
        case .aggregate: IOSAggregatePage(walkthrough: walkthrough)
        case .schemes: IOSSchemesPage()
        case .smells: IOSSmellsPage(walkthrough: walkthrough)
        case .tallies: IOSTalliesConceptPage()
        case .create: IOSStarterTalliesPage(walkthrough: walkthrough, replay: replay)
        case .surfaces: IOSSurfacesPage(replay: replay)
        }
    }

    /// Writes from the Next/Back buttons animate the pager like a swipe.
    private var animatedPage: Binding<OnboardingPage> {
        Binding(get: { page }, set: { go(to: $0) })
    }

    private func go(to target: OnboardingPage) {
        withAnimation(reduceMotion ? nil : .smooth) { page = target }
    }

    private func goBack() {
        guard index > 0 else { return }
        go(to: pages[index - 1])
    }

    private func goNext() {
        if isLast { onFinish() } else { go(to: pages[index + 1]) }
    }

    private var primaryTitle: String {
        if isLast { return replay ? "Done" : "Get Started" }
        return page == .welcome ? "Continue" : "Next"
    }

    /// Progress dots over one full-width primary button — the thumb's end
    /// of the screen, where a phone's onboarding keeps its one action.
    private var footer: some View {
        VStack(spacing: 12) {
            HStack(spacing: 7) {
                ForEach(pages) { dot in
                    Circle()
                        .fill(dot == page ? AnyShapeStyle(.tint) : AnyShapeStyle(.quaternary))
                        .frame(width: 7, height: 7)
                }
            }
            .accessibilityElement()
            .accessibilityLabel(String(localized: .onboardingPageOf(index + 1, pages.count)))
            Button(action: goNext) {
                Text(primaryTitle)
                    .font(.headline)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .frame(maxWidth: 420)
        }
        // The bar spans the screen; only the button caps its width.
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 20)
        .padding(.top, 10)
        .padding(.bottom, 8)
        .background(.bar)
    }
}

/// The sequence's pages, in order. `tour` is the walkthrough proper — the
/// seven pages the Mac's `WalkthroughView` shows — and a replay shows only
/// those.
enum OnboardingPage: Int, Identifiable, CaseIterable {
    case welcome, marks, aggregate, schemes, smells, tallies, create, surfaces

    var id: Int { rawValue }

    static let tour: [OnboardingPage] = [.marks, .aggregate, .schemes, .smells,
                                         .tallies, .create, .surfaces]
}

// MARK: - Shared page chrome

/// Common scaffold for a walkthrough page: mono step numeral + script
/// heading + subtitle, then the page's interactive content — one vertical
/// scroll, capped to a readable column on iPad.
struct IOSWalkthroughPage<Content: View>: View {
    let page: OnboardingPage
    let title: String
    var subtitle: String? = nil
    @ViewBuilder var content: Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(String(format: "%02d", page.rawValue))
                        .font(.title3.monospacedDigit().weight(.semibold))
                        .foregroundStyle(.tint)
                    Text(title)
                        // The brand script where the build bundles it; the
                        // sans otherwise (see `Brand.script`).
                        .font(Brand.script(28) ?? .title2.weight(.semibold))
                }
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isHeader)
                if let subtitle {
                    Text(subtitle)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                content
                    .padding(.top, 14)
            }
            .frame(maxWidth: 560, alignment: .leading)
            .padding(.horizontal, 20)
            .padding(.vertical, 16)
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        .scrollDismissesKeyboard(.interactively)
    }
}

// MARK: - Welcome

/// The Mac welcome step on a phone: the tagline masthead, then the one
/// optional setup — iCloud sync — as a card. Everything works locally
/// without it, so the card never blocks Continue.
private struct IOSWelcomePage: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                // The app icon's own marks (#355), rendered from the icon's
                // SVG, so the first screen matches the icon that opened it.
                // The flat glyph stays as the fallback.
                Group {
                    if let motif = Brand.lockupImage("IconMotif", for: colorScheme) {
                        motif
                            .resizable()
                            .interpolation(.high)
                            .scaledToFit()
                            .frame(width: 96, height: 96)
                    } else {
                        TallyMarkIcon(size: 64)
                            .foregroundStyle(Brand.brandGradient)
                    }
                }
                .accessibilityHidden(true)
                .padding(.bottom, 20)
                // The masthead leads with the tagline, as on the website:
                // the real-face lockup art, the system stand-in as fallback.
                if let tagline = Brand.lockupImage("Tagline", for: colorScheme) {
                    tagline
                        .resizable()
                        .interpolation(.high)
                        .scaledToFit()
                        .frame(maxWidth: 320, maxHeight: 54)
                        .accessibilityLabel(String(localized: .onboardingCountWhatCounts))
                } else {
                    Text(.onboardingCountWhatCounts)
                        .font(Brand.promo(36))
                }
                Text(.onboardingMarkTheMomentsOf)
                    .font(.title3)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.top, 14)
                Text(.onboardingWelcomeToMomentTally)
                    .font(.headline)
                    .foregroundStyle(.secondary)
                    .padding(.top, 44)
                    .padding(.bottom, 12)
                VStack(spacing: 10) {
                    // The card stays visible in demo mode, just disabled —
                    // a demo never reaches a real server.
                    if model.isDemo {
                        Label(String(localized: .onboardingDemoModeRunningOn),
                              systemImage: "sparkles")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    SyncCard()
                    Text(.onboardingOptionalAndAlwaysAvailable)
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                        .multilineTextAlignment(.center)
                }
            }
            .frame(maxWidth: 460)
            .padding(.horizontal, 20)
            .padding(.top, 36)
            .padding(.bottom, 16)
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
    }
}

/// The welcome step's iCloud card: Settings' sync section, cut down to its
/// connect action. Same model calls as `GeneralSettingsView`.
private struct SyncCard: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "arrow.triangle.2.circlepath.icloud")
                    .font(.title2)
                    .foregroundStyle(.tint)
                    .frame(width: 32)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(.onboardingUsingMomentTallyOn)
                        .font(.body.weight(.medium))
                    Text(.onboardingSyncMomentsMarksAnd)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            if model.cloudSync != nil {
                Label(String(localized: .onboardingIcloudSyncIsOn), systemImage: "checkmark.circle.fill")
                    .font(.callout)
                    .foregroundStyle(.green)
            } else if !BuildEntitlements.cloudKitAvailable {
                Text(.onboardingIcloudSyncIsntAvailable)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                Button {
                    Task { await model.connectCloudKit() }
                } label: {
                    HStack {
                        if model.isConnectingSync { ProgressView() }
                        Text(model.isDemo ? String(localized: .onboardingDisabledInDemoMode) : String(localized: .onboardingUseIcloud))
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .disabled(model.isDemo || model.isConnectingSync)
                if let error = model.syncConnectError {
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(.red)
                        .lineLimit(3)
                }
            }
        }
        .padding(14)
        .background(.fill.quaternary, in: RoundedRectangle(cornerRadius: 14))
    }
}
#endif

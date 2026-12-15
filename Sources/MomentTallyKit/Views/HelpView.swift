import SwiftUI

/// The Help tab: a "Replay the tour" launcher up top (issue #192 — the
/// interactive walkthrough explains the app better than any of the prose
/// below it), then static copy explaining the data model and each surface of
/// the app, one collapsible card per section (first card open by default).
/// The subtleties documented here (key/value split, server-vs-local colors,
/// tag sets as launch presets, review rewrites bounded by the scan) otherwise
/// live only in code comments — keep the sections short and cheap to amend as
/// features change.
package struct HelpView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.replayTour) private var replayTour
    @State private var expanded: Set<String> = []

    package init() {}

    package var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                // Each shell injects its own tour presenter (#125): the
                // Mac's walkthrough window, the iOS full-screen pager.
                if let replayTour {
                    ReplayTourCard { replayTour() }
                }
                ForEach(HelpSection.all) { section in
                    HelpSectionCard(section: section, isExpanded: binding(for: section.id))
                }
                // iOS shows About at the foot of Settings instead (#345).
                #if os(macOS)
                AboutCard(isExpanded: binding(for: AboutCard.id))
                #endif
            }
            .frame(maxWidth: 620, alignment: .leading)
            .frame(maxWidth: .infinity)
            .padding(20)
        }
    }

    private func binding(for id: String) -> Binding<Bool> {
        Binding(
            get: { expanded.contains(id) },
            set: { open in
                if open { expanded.insert(id) } else { expanded.remove(id) }
            })
    }

    /// "1.2.0 (347)" from the bundle's Info.plist; a bare SwiftPM binary
    /// (`just run-dev`) has no bundle metadata and reads "dev". Fileprivate:
    /// the About card shows the same string.
    fileprivate static var versionString: String {
        guard let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String
        else { return "dev" }
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String
        return build.map { "\(version) (\($0))" } ?? version
    }
}

/// The tour launcher, dressed as the section cards below it so the tab stays
/// one visual list — but a one-click action, not a disclosure: the whole card
/// reopens the onboarding walkthrough in replay mode.
private struct ReplayTourCard: View {
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: "play.circle")
                    .frame(width: 20)
                    .foregroundStyle(.tint)
                VStack(alignment: .leading, spacing: 2) {
                    Text(.helpLearnMomentTally)
                        .font(Brand.script(16) ?? .headline)
                    Text(.helpGetFamiliarWithMoment)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                Image(systemName: "arrow.up.forward")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .contentShape(Rectangle())
            .padding(12)
            .background(.quinary, in: RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain)
    }
}

/// One section as a card: a full-width clickable header (icon, title,
/// chevron) over the body, which is paragraphs — optionally interleaved with
/// a numbered rule list — shown only while expanded.
private struct HelpSectionCard: View {
    let section: HelpSection
    @Binding var isExpanded: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(.easeOut(duration: 0.15)) { isExpanded.toggle() }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: section.symbol)
                        .frame(width: 20)
                        .foregroundStyle(.tint)
                    Text(section.title)
                        // Brand script when bundled (sized up for its small
                        // x-height), the sans headline otherwise.
                        .font(Brand.script(16) ?? .headline)
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.tertiary)
                        .rotationEffect(.degrees(isExpanded ? 90 : 0))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if isExpanded {
                VStack(alignment: .leading, spacing: 10) {
                    paragraphs(of: section.body)
                    if !section.rules.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            ForEach(Array(section.rules.enumerated()), id: \.offset) { index, rule in
                                HStack(alignment: .firstTextBaseline, spacing: 10) {
                                    Text(String(format: "%02d", index + 1))
                                        .font(.caption.monospacedDigit().weight(.semibold))
                                        .foregroundStyle(.tint)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(rule.heading)
                                            .font(.callout.weight(.semibold))
                                        bodyText(rule.detail)
                                    }
                                }
                            }
                        }
                        .padding(.vertical, 2)
                    }
                    if let footer = section.footer {
                        paragraphs(of: footer)
                    }
                }
                .padding(.top, 10)
                .padding(.leading, 28)  // align body under the title, past the icon
            }
        }
        .padding(12)
        .background(.quinary, in: RoundedRectangle(cornerRadius: 10))
    }

    @ViewBuilder
    private func paragraphs(of text: String) -> some View {
        ForEach(text.components(separatedBy: "\n\n"), id: \.self) { paragraph in
            bodyText(paragraph)
        }
    }

    /// `.init` so the string is parsed as markdown.
    private func bodyText(_ markdown: String) -> some View {
        Text(.init(markdown))
            .font(.callout)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}

private struct HelpSection: Identifiable {
    struct Rule {
        let heading: String
        let detail: String   // inline markdown
    }

    let title: String
    let symbol: String
    let body: String         // inline markdown; \n\n separates paragraphs
    var rules: [Rule] = []   // numbered list rendered between body and footer
    var footer: String? = nil
    var id: String { title }

    static let all: [HelpSection] = [
        HelpSection(
            title: String(localized: .helpTheDataModel),
            symbol: "cube",
            body: String(localized: .helpTimeIsTrackedAs)),
        HelpSection(
            title: String(localized: .helpChoosingGoodMarks),
            symbol: "tag",
            body: String(localized: .helpMarksAreTheWhole),
            rules: [
                Rule(
                    heading: String(localized: .helpMarkWhatYoullQuery),
                    detail: String(localized: .helpIfYoudNeverGroup)),
                Rule(
                    heading: String(localized: .helpKeepValuesFromA),
                    detail: String(localized: .helpEveryDistinctValueIs)),
                Rule(
                    heading: String(localized: .helpOneFactPerKey),
                    detail: String(localized: .helpProjectDeliverableAndType)),
                Rule(
                    heading: String(localized: .helpPickKeyNamesOnce),
                    detail: String(localized: .helpProjOnMondaysAnd)),
                Rule(
                    heading: String(localized: .helpMirrorSystemsYoullJoin),
                    detail: String(localized: .helpToLineTimeUp)),
                Rule(
                    heading: String(localized: .helpDecideWhatUnmarkedMeans),
                    detail: String(localized: .helpAMomentWithNo)),
            ],
            footer: String(localized: .helpAStarterSchemaThat)),
        HelpSection(
            title: String(localized: .helpProMovesTallyPatterns),
            symbol: "sparkles",
            body: String(localized: .helpThreeShapesOfTally),
            rules: [
                Rule(
                    heading: String(localized: .helpQuickMarksOnly),
                    detail: String(localized: .helpATallyWithNo)),
                Rule(
                    heading: String(localized: .helpLeaveAValueBlank),
                    detail: String(localized: .helpATallyCanCarry)),
                Rule(
                    heading: String(localized: .helpScaleOutToClients),
                    detail: String(localized: .helpOneTallyPerEngagement)),
            ]),
        HelpSection(
            title: String(localized: .helpStartTimersFromThe),
            symbol: "menubar.arrow.up.rectangle",
            body: String(localized: .helpStartCountingTimeFor)),
        HelpSection(
            title: String(localized: .helpViewAndEditMoments),
            symbol: "list.bullet.rectangle",
            body: String(localized: .helpClickARowTo)),
        HelpSection(
            title: String(localized: .helpGraphYourStatisticsIn),
            symbol: "chart.pie",
            body: String(localized: .helpABreakdownIsA)),
        HelpSection(
            title: String(localized: .helpReviewAndCorrectYour),
            symbol: "pencil.line",
            body: String(localized: .helpTheLogViewIs)),
    ]
}

// MARK: About Moment Tally (#115, PR #202)

/// The open-source components in this build, one entry per license text in
/// the resource bundle. The MAS variant's list omits Sparkle and
/// swift-argument-parser: that binary links no updater and bundles no CLI,
/// so their notices would credit code the user didn't receive. Internal (not
/// fileprivate) so the resource-drift test can see it.
package struct Acknowledgement: Identifiable {
    package let name: String
    package let detail: String
    package let license: String
    /// Filename (no extension) of the bundled license text.
    package let resource: String

    package init(name: String, detail: String, license: String, resource: String) {
        self.name = name
        self.detail = detail
        self.license = license
        self.resource = resource
    }

    package var id: String { name }

    /// The full license text; nil only if this list and the resource bundle
    /// drift apart, which AcknowledgementTests pins.
    package var licenseText: String? {
        Bundle.kit.url(forResource: resource, withExtension: "txt")
            .flatMap { try? String(contentsOf: $0, encoding: .utf8) }
    }

    package static let all: [Acknowledgement] = {
        var all = [
            Acknowledgement(
                name: "GRDB.swift",
                detail: String(localized: .helpTheSqliteToolkitBehind),
                license: "MIT License",
                resource: "GRDB-MIT"),
        ]
        // Only the Mac's direct-download build links Sparkle and bundles
        // the CLI: the App Store Mac build and the iOS app have neither.
        #if !MAS_BUILD && os(macOS)
        all += [
            Acknowledgement(
                name: "Sparkle",
                detail: String(localized: .helpTheInAppUpdate),
                license: "MIT License",
                resource: "Sparkle-MIT"),
            Acknowledgement(
                name: "swift-argument-parser",
                detail: String(localized: .helpCommandParsingInThe),
                license: "Apache License 2.0",
                resource: "SwiftArgumentParser-Apache"),
        ]
        #endif
        return all
    }()
}

/// The About card: an About This Mac-style masthead — the gradient tally
/// motif and Morganite Pro wordmark at display size, centered with air
/// around them — over the maker/copyright lines, then the left-aligned
/// licensed-typeface attributions and open-source acknowledgements (a line
/// per component with its license text expandable underneath, so the
/// notices those licenses ask for ship inside the app rather than in a
/// file nobody finds).
package struct AboutCard: View {
    package static let id = "about"
    @Binding package var isExpanded: Bool

    package init(isExpanded: Binding<Bool>) {
        self._isExpanded = isExpanded
    }

    package var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(.easeOut(duration: 0.15)) { isExpanded.toggle() }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "info.circle")
                        .frame(width: 20)
                        .foregroundStyle(.tint)
                    Text(.commonAboutMomentTally)
                        .font(Brand.script(16) ?? .headline)
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.tertiary)
                        .rotationEffect(.degrees(isExpanded ? 90 : 0))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if isExpanded {
                AboutContent(creditsIndent: 28)  // align with the other cards' bodies
                    .padding(.top, 10)
            }
        }
        .padding(12)
        .background(.quinary, in: RoundedRectangle(cornerRadius: 10))
    }
}

/// About on iOS (#345): its own page, pushed from the last row of
/// Settings, as About sits under Settings › General on the system.
package struct AboutView: View {
    package init() {}

    package var body: some View {
        ScrollView {
            AboutContent(creditsIndent: 0)
                .frame(maxWidth: 620, alignment: .leading)
                .frame(maxWidth: .infinity)
                .padding(20)
        }
        .navigationTitle(String(localized: .helpAbout))
        .navigationBarTitleDisplayModeInlineIfAvailable()
    }
}

/// What About says, shared by the Mac Help card and the iOS page: the
/// masthead, then the licensed-typeface attributions and the open-source
/// acknowledgements.
private struct AboutContent: View {
    var creditsIndent: CGFloat
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            masthead
            VStack(alignment: .leading, spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    attribution(String(localized: .helpMorganiteProUsedWith))
                    attribution(String(localized: .helpPalmSpringsUsedWith))
                }
                Text(.helpMomentTallyBuildsOn)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                ForEach(Acknowledgement.all) { AcknowledgementRow(item: $0) }
            }
            .padding(.leading, creditsIndent)
        }
    }

    /// The mock's centered stack: motif, wordmark, version, then the by-line
    /// block. Point sizes leave the 384px motif and 256px wordmark renders
    /// ~3× headroom on Retina.
    private var masthead: some View {
        VStack(spacing: 0) {
            if let motif = Brand.lockupImage("Motif", for: colorScheme) {
                motif
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
                    .frame(height: 120)
                    .accessibilityHidden(true)  // decorative; the wordmark speaks
            }
            if let wordmark = Brand.lockupImage("Wordmark", for: colorScheme) {
                wordmark
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
                    .frame(height: 64)
                    .accessibilityLabel(String(localized: .helpMomentTally))
                    .padding(.top, 18)
            } else {
                Brand.wordmark(size: 34)
                    .padding(.top, 18)
            }
            Text(verbatim: "v\(HelpView.versionString)")
                .font(.caption)
                .foregroundStyle(.tertiary)
                .padding(.top, -1)
            VStack(spacing: 3) {
                Text(.helpMomentTallyByStreetfortress)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Text(.helpCopyright2026StevenFitzpatrick)
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                Text(.init("[www.streetfortress.com](https://www.streetfortress.com)"))
                    .font(.caption)
            }
            .padding(.top, 24)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 24)
    }

    /// `.init` so the string is parsed as markdown (bold + links).
    private func attribution(_ markdown: String) -> some View {
        Text(.init(markdown))
            .font(.caption)
            .foregroundStyle(.secondary)
    }
}

/// Name and role on the left, the license name as a disclosure toggle on the
/// right; the full text unfolds beneath, selectable for copying.
private struct AcknowledgementRow: View {
    let item: Acknowledgement
    @State private var showsLicense = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            // One line where it fits (the Mac); a phone stacks the
            // detail under the name rather than wrapping all three.
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    name
                    Text(verbatim: "— \(item.detail)")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize()
                    Spacer()
                    licenseToggle
                }
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    VStack(alignment: .leading, spacing: 2) {
                        name
                        Text(item.detail)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    licenseToggle
                }
            }
            if showsLicense, let text = item.licenseText {
                Text(text)
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(8)
                    .background(.quinary, in: RoundedRectangle(cornerRadius: 6))
            }
        }
    }

    private var name: some View {
        Text(item.name)
            .font(.callout.weight(.semibold))
            .fixedSize()
    }

    private var licenseToggle: some View {
        Button {
            withAnimation(.easeOut(duration: 0.15)) { showsLicense.toggle() }
        } label: {
            HStack(spacing: 3) {
                Text(item.license)
                Image(systemName: "chevron.right")
                    .font(.caption2.weight(.semibold))
                    .rotationEffect(.degrees(showsLicense ? 90 : 0))
            }
            .font(.caption)
            .foregroundStyle(.tint)
            .fixedSize()
        }
        .buttonStyle(.plain)
    }
}

private extension View {
    /// The inline title on iOS; the Mac has no title display modes.
    @ViewBuilder
    func navigationBarTitleDisplayModeInlineIfAvailable() -> some View {
        #if os(iOS)
        navigationBarTitleDisplayMode(.inline)
        #else
        self
        #endif
    }
}

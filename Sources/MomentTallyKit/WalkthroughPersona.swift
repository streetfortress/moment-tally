import Foundation

/// One way people run Moment Tally — a card on the walkthrough's create
/// page, whose editor also includes the persona's suggested quick labels by
/// default. Shared by both shells' create pages (Mac `WalkthroughView`, iOS
/// `IOSStarterTalliesPage`), so a persona reads the same on every device.
package struct WalkthroughPersona: Identifiable {
    package let name: String
    package let symbol: String
    /// The primary keys, with example values — hints, never prefilled.
    /// A nil example seeds a *valueless* label, the concept page's
    /// prompt-per-start workflow. (The work *type* is deliberately
    /// absent: that's a quick label's job, not a set's — the editor
    /// suggests those below the rows.)
    package let rows: [(key: String, example: String?)]
    /// The example set name woven into the editor's prompt — Tab in the
    /// empty name field accepts it verbatim.
    package let nameExample: String
    /// The editor's suggested quick labels, seeded as editable rows —
    /// kinds of work under the conventional key `type:` for the working
    /// personas; Leisure's instead carry one key per hobby, the
    /// quick-labels-only pattern the concept page teased.
    package let quickLabels: [(key: String, value: String)]
    package var id: String { name }

    /// The editor's name-field prompt: a directive nudge toward a readable,
    /// chart-legend-friendly set name, phrased around the example labels.
    package var nameHint: String { String(localized: .walkthroughPersonaPickSomethingReadableLike(nameExample)) }

    /// The conventional quick-label key — adopted outright on page 6.
    package static let quickKey = "type"

    /// The App Store submission's four: common cases over coverage, and —
    /// per the #27 breadth pass — none of them programmer-centric (the old
    /// Programming card's `repo:`/`issue:` examples read as insider
    /// vocabulary to the wider audience). Freelance deliberately mirrors
    /// the concept page's mock set — same valueless `deliverable:`, same
    /// quick-label trio — so the card reads as "that thing you just
    /// clicked around, for real". Leisure is the quick-labels-only set
    /// the concept page's caption promised.
    package static let all: [WalkthroughPersona] = [
        WalkthroughPersona(name: "Freelance", symbol: "briefcase",
                           rows: [("client", "acme"),
                                  ("deliverable", nil)],
                           nameExample: "Client Rebrand",
                           quickLabels: [("type", "design"),
                                         ("type", "revisions"),
                                         ("type", "invoicing")]),
        WalkthroughPersona(name: "Studying", symbol: "graduationcap",
                           rows: [("course", "linear-algebra"),
                                  ("topic", nil)],
                           nameExample: "Linear Algebra",
                           quickLabels: [("type", "lecture"),
                                         ("type", "group-session"),
                                         ("type", "homework")]),
        WalkthroughPersona(name: "Creative Work", symbol: "paintbrush",
                           rows: [("project", "wedding-shoot")],
                           nameExample: "Wedding Shoot",
                           quickLabels: [("type", "photoshoot"),
                                         ("type", "editing")]),
        WalkthroughPersona(name: "Leisure", symbol: "sofa",
                           rows: [],
                           nameExample: String(localized: .walkthroughPersonaOffTheClock),
                           quickLabels: [("book", "the-wayfinder"),
                                         ("game", "baldurs-gate"),
                                         ("show", "ted-lasso")]),
    ]

    package static func named(_ id: String) -> WalkthroughPersona? {
        all.first { $0.id == id }
    }
}

import SwiftUI
import MomentTallyCore

/// "Take me to this section of the app" — the seam that lets portable views
/// route without knowing what navigation looks like on their platform
/// (#124). The Mac injects a handler that fronts the settings window on the
/// right tab (SettingsWindowManager); the iOS root selects the matching tab
/// or presents the matching sheet. The default is a no-op so previews and
/// tests need no plumbing.
package struct OpenAppSectionAction {
    package var handler: (SettingsTab) -> Void

    package init(handler: @escaping (SettingsTab) -> Void) {
        self.handler = handler
    }

    package func callAsFunction(_ tab: SettingsTab) {
        handler(tab)
    }
}

/// "Edit this moment" — the seam beside `openAppSection` for surfaces that
/// show a span but don't host its editor (the Calendar's blocks, the Marks
/// moment list). Nil, the default, is the #130 hand-off: the Log tab opens
/// with the span's row expanded — the Mac's choice, since a popover on a
/// dense grid was cramped. iOS injects a sheet over whatever is on screen,
/// which keeps the user's place (a week, a Marks stack) instead.
package struct EditSpanAction {
    package var handler: (TimeSpan) -> Void

    package init(handler: @escaping (TimeSpan) -> Void) {
        self.handler = handler
    }

    package func callAsFunction(_ span: TimeSpan) {
        handler(span)
    }
}

extension EnvironmentValues {
    @Entry package var openAppSection = OpenAppSectionAction { _ in }

    /// See `EditSpanAction`; nil hands the span to the Log.
    @Entry package var editSpan: EditSpanAction? = nil

    /// Replay the onboarding tour — injected by each shell (the Mac's
    /// walkthrough window, the iOS full-screen pager); Help hides its
    /// replay card when absent.
    @Entry package var replayTour: (() -> Void)? = nil

    /// Set when the view is one section of a taller scroll an ancestor
    /// owns (#280, the iPad portrait arrangement): the view drops its own
    /// ScrollView, lays out at its natural height, and scrolls through
    /// this proxy instead of one of its own. Nil — the default — is the
    /// standalone view that scrolls itself.
    @Entry package var outerScroll: ScrollViewProxy? = nil
}

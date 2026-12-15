#if os(iOS)
import Foundation

/// The seam between the Stop buttons of the Live Activity and the store.
///
/// Each row's button runs `StopTimerIntent`, a `LiveActivityIntent`, so
/// the system performs it in the app's process, launched in the background
/// when the app isn't running. The intent lives in the Xcode targets
/// (ios/Shared) and cannot see the kit; the iOS shell installs `handler`
/// at launch, and the intent calls through it.
public enum LiveTimerStop {
    /// Stops the span with this id in the store, then brings the activity
    /// in line with what still runs: that row goes, or the whole activity
    /// ends with the last span. It returns only after both, because a
    /// background launch can be suspended as soon as the intent returns.
    /// A failed write leaves the row up: the timer still runs, and the
    /// activity must say so. Installed by the iOS shell; nil in the widget
    /// extension, which has no store.
    @MainActor public static var handler: ((Int) async -> Void)?

    @MainActor
    public static func stop(spanID: Int) async {
        await handler?(spanID)
    }
}
#endif

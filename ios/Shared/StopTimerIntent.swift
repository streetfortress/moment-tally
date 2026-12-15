import AppIntents
import MomentTallyActivity

/// The Stop button of the timer's Live Activity (#374). Both the app and
/// the widget extension compile this file: the extension needs the type
/// to draw the button, and the app needs it to run. As a
/// `LiveActivityIntent` it runs in the app's process, launched in the
/// background when the app is not running, where the store is. It lives
/// here, not in the package, so that its App Intents metadata lands in
/// each bundle with no `AppIntentsPackage` setup (see
/// Sources/MomentTallyActivity/README.md).
///
/// The three strings below are the one place English stays in Swift (#326):
/// the App Intents metadata processor halts the build unless an intent's
/// title, description and parameter titles are string literals, so no
/// generated symbol can stand in. They are keyed by their own text in
/// ios/App/Localizable.xcstrings and ios/Widgets/Localizable.xcstrings, one
/// catalog per target that compiles this file; translations go under those
/// keys.
struct StopTimerIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Stop Timer"
    static let description = IntentDescription("Stops a running Moment Tally timer.")
    /// The button's own action, not a Shortcuts action: the span id means
    /// nothing outside the activity that holds it.
    static let isDiscoverable = false

    @Parameter(title: "Timer")
    var spanID: Int

    init() {}

    init(spanID: Int) {
        self.spanID = spanID
    }

    func perform() async throws -> some IntentResult {
        await LiveTimerStop.stop(spanID: spanID)
        return .result()
    }
}

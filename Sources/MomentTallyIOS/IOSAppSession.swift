#if os(iOS)
import MomentTallyKit

/// What the iOS app holds for the life of its process, outside any scene
/// (#374). The `AppModel` used to live in the root view's state, but the
/// Live Activity's Stop button can launch the app in the background, with
/// no scene and so no root view. The intent then needs the same model,
/// opened on the same store, that a scene connected later renders. Every
/// scene shares it, as the Mac's single `MomentTallyApp` does.
@MainActor
enum IOSAppSession {
    static let model = AppModel()
    static let liveActivities = LiveActivityController(model: model)
}

/// The launch hook for the Xcode shell's `@main` (ios/App): it runs in
/// every launch, a background one included, before the system performs
/// an intent.
@MainActor
public enum IOSAppLaunch {
    public static func configure() {
        IOSAppSession.liveActivities.start()
    }
}
#endif

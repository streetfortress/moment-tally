import ActivityKit
import MomentTallyActivity
import SwiftUI
import WidgetKit

/// The widget extension's entry point. Today it holds the running timer's
/// Live Activity (#374); the Home Screen launcher (#375) joins it here.
@main
struct MomentTallyWidgets: WidgetBundle {
    var body: some Widget {
        TimerLiveActivity()
    }
}

/// Wires the package's views (Sources/MomentTallyActivity) to the Stop
/// intent, whose type only the Xcode targets have. Each row's button
/// stops its own span.
struct TimerLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: TimerActivityAttributes.self) { context in
            TimerActivityBanner(state: context.state) { StopTimerIntent(spanID: $0) }
                .activityBackgroundTint(.black.opacity(0.8))
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            let tint = context.state.rows.first.map { Color(activityHex: $0.tint.hex) }
            return DynamicIsland {
                DynamicIslandExpandedRegion(.bottom) {
                    TimerActivityRows(state: context.state) { StopTimerIntent(spanID: $0) }
                        .foregroundStyle(.white)
                }
            } compactLeading: {
                TimerActivityCompactLeading(state: context.state)
            } compactTrailing: {
                TimerActivityCompactTrailing(state: context.state)
            } minimal: {
                TimerActivityMinimal(state: context.state)
            }
            .keylineTint(tint ?? .accentColor)
        }
    }
}

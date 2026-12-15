#if os(iOS)
import ActivityKit
import MomentTallyActivity
import MomentTallyCore
import MomentTallyKit
import Observation
import OSLog
import SwiftUI

/// Keeps the timers' Live Activity (#374) in step with the model: one
/// activity for all of `activeTimers`, as the Mac's menu bar shows one
/// clock. A row per span, oldest first, then a count.
///
/// It reconciles rather than reacts to buttons. Every path that changes
/// the running spans — the launcher, the Log, a sync pull, a Stop button
/// on the activity — rewrites `activeTimers`, and the controller follows
/// that through observation. The first span to start requests the
/// activity, later changes update it, and the last stop ends it.
///
/// What it cannot do: start an activity while the app is in the
/// background. A span started on the Mac and synced during a background
/// refresh shows up on the next foreground. Only an APNs push from a
/// server could start it sooner, and the app has no server.
@MainActor
final class LiveActivityController {
    private let model: AppModel
    private let log = Logger(subsystem: "com.streetfortress.MomentTally",
                             category: "LiveActivity")
    /// Reconciles run one at a time, so two quick changes cannot both
    /// request an activity.
    private var pending: Task<Void, Never>?
    /// The spans that ran when the user swiped the activity away. It
    /// stays off the Lock Screen until a span outside this set starts,
    /// and the set clears when nothing runs.
    private var declinedSpanIDs: Set<Int> = []
    /// Activities this controller ended, so their dismissal is not read
    /// as the user's.
    private var endedByApp: Set<String> = []
    private var started = false

    init(model: AppModel) {
        self.model = model
    }

    /// Install the Stop seam and start to follow the model. Idempotent.
    func start() {
        guard !started else { return }
        started = true
        LiveTimerStop.handler = { [weak self] id in
            guard let self else { return }
            await self.model.stop(id: id)
            // Settle the activity before the intent returns: a background
            // launch can be suspended right after.
            self.enqueue(self.model.liveTimerSnapshot)
            await self.pending?.value
        }
        observe()
    }

    /// Reconcile without a model change: on the return to the foreground,
    /// where the system may have ended the activity at its 8-hour cap.
    func reconcile() {
        enqueue(model.liveTimerSnapshot)
    }

    private func observe() {
        let snapshot = withObservationTracking {
            model.liveTimerSnapshot
        } onChange: { [weak self] in
            Task { @MainActor in self?.observe() }
        }
        enqueue(snapshot)
    }

    private func enqueue(_ snapshot: LiveTimerSnapshot?) {
        let previous = pending
        pending = Task {
            await previous?.value
            await apply(snapshot)
        }
    }

    private func apply(_ snapshot: LiveTimerSnapshot?) async {
        let live = Activity<TimerActivityAttributes>.activities.filter {
            $0.activityState == .active || $0.activityState == .stale
        }
        // One activity at most: keep the first, end any other.
        for extra in live.dropFirst() {
            await end(extra)
        }
        guard let snapshot else {
            if let only = live.first { await end(only) }
            declinedSpanIDs = []
            return
        }

        if let kept = live.first {
            if kept.content.state != snapshot.state {
                await kept.update(ActivityContent(state: snapshot.state, staleDate: nil))
            }
            return
        }
        guard !Set(snapshot.spanIDs).isSubset(of: declinedSpanIDs),
              ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        declinedSpanIDs = []
        do {
            let activity = try Activity.request(
                attributes: TimerActivityAttributes(),
                content: ActivityContent(state: snapshot.state, staleDate: nil),
                pushType: nil)
            watch(activity)
        } catch {
            // The activity mirrors the timers; it never blocks them. A
            // request fails in the background, or at the system's activity
            // limit, and the timers run on either way, so there is no alert.
            log.info("Live Activity request failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    private func end(_ activity: Activity<TimerActivityAttributes>) async {
        endedByApp.insert(activity.id)
        await activity.end(nil, dismissalPolicy: .immediate)
    }

    /// A dismissal the app did not cause, before the activity ended, is
    /// the user's swipe on the Lock Screen. An end at the 8-hour cap
    /// reads `.ended` first, so the spans get a new activity on the next
    /// foreground.
    private func watch(_ activity: Activity<TimerActivityAttributes>) {
        let id = activity.id
        Task { [weak self] in
            var sawEnd = false
            for await state in activity.activityStateUpdates {
                switch state {
                case .ended:
                    sawEnd = true
                case .dismissed:
                    guard let self else { return }
                    if !sawEnd, !self.endedByApp.contains(id) {
                        self.declinedSpanIDs = Set(self.model.activeTimers.map(\.id))
                    }
                    self.endedByApp.remove(id)
                    return
                default:
                    break
                }
            }
        }
    }
}

/// What the activity shows, derived from the model, and which spans ran.
struct LiveTimerSnapshot: Equatable {
    var spanIDs: [Int]
    var state: TimerActivityAttributes.ContentState
}

extension AppModel {
    /// The running spans as the activity's rows, with the same icon, name,
    /// tint and chip colors the launcher gives them. Nil when nothing runs.
    var liveTimerSnapshot: LiveTimerSnapshot? {
        guard !activeTimers.isEmpty else { return nil }
        let limit = TimerActivityAttributes.ContentState.rowLimit
        let rows = activeTimers.prefix(limit).map(liveTimerRow(for:))
        return LiveTimerSnapshot(
            spanIDs: activeTimers.map(\.id),
            state: TimerActivityAttributes.ContentState(
                rows: rows, moreRunning: activeTimers.count - rows.count))
    }

    private func liveTimerRow(for span: TimeSpan) -> TimerActivityAttributes.Row {
        let tally = tagSet(for: span)
        let tint: Color
        if let tally {
            tint = cardTint(for: tally)
        } else if let first = span.labels.first {
            tint = tagColor(for: first.key, value: first.value)
        } else {
            tint = .accentColor
        }
        let chipLimit = TimerActivityAttributes.Row.chipLimit
        let chips = span.labels.prefix(chipLimit).map { label in
            TimerActivityAttributes.Chip(
                text: label.value.isEmpty ? label.key : "\(label.key): \(label.value)",
                swatch: .init(tagColor(for: label.key, value: label.value)))
        }
        let name = tally?.name ?? ""
        return TimerActivityAttributes.Row(
            spanID: span.id,
            start: span.start,
            title: name.isEmpty ? nil : name,
            icon: tally.map { $0.symbol == TagSet.markSymbol ? .mark : .symbol($0.symbol) },
            tint: .init(tint),
            chips: chips,
            moreChips: span.labels.count - chips.count)
    }
}

extension TimerActivityAttributes.Swatch {
    /// The color with the kit's text-color rule, so a chip on the Lock
    /// Screen reads as its twin in the app.
    init(_ color: Color) {
        self.init(hex: color.hexString ?? "#2196f3",
                  darkContent: color.contrastingTextColor == .black)
    }
}
#endif

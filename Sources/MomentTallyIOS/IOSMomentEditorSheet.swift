#if os(iOS)
import SwiftUI
import MomentTallyCore
import MomentTallyKit

/// "Edit this moment" as a sheet over whatever is on screen — the iOS
/// answer to the `editSpan` seam. The Mac hands a tapped block to the Log
/// (#130) because a popover on its dense grid was cramped; a sheet covers
/// the grid instead of squeezing into it, and keeps the user's place — a
/// week in the Calendar, a stack three screens deep under History → Marks.
///
/// The body is the Log row's own `TimeSpanEditorView`, both regimes:
/// finished spans edit local drafts, running spans the shared session
/// (claimed by the root before presenting). Dismissing by swipe commits,
/// as collapsing a Log row does (#224).
struct IOSMomentEditorSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    /// The moment the sheet edits. New Timer re-anchors it onto the span it
    /// just started, like the Log's row does.
    @State private var span: TimeSpan

    init(span: TimeSpan) {
        _span = State(initialValue: span)
    }

    var body: some View {
        let current = live(span)
        NavigationStack {
            // The editor is a Form on iOS, with its own toolbar.
            TimeSpanEditorView(span: current, onDone: { dismiss() }) { started in
                span = started
            }
            // Drafts belong to one span: a re-anchor starts fresh ones.
            .id(span.id)
            .navigationTitle(current.isRunning ? String(localized: .momentEditorRunningMoment) : String(localized: .commonEditMoment))
            .navigationBarTitleDisplayMode(.inline)
        }
        // Glass at the medium detent lets the grid behind show through the
        // fields; an opaque backing keeps them legible. Grouped, so the
        // form's sections stand out from it.
        .presentationBackground(Color(.systemGroupedBackground))
        .presentationDetents([.medium, .large])
        // Closed by Save, Cancel, Delete, or a swipe. A running moment's
        // session closes with the sheet, committing what's drafted, as the
        // Mac popover closing does (#70); the editor's own teardown already saved
        // a finished one's drafts (#224). Cancel cleared the session
        // first, so nothing is written for it.
        .onDisappear {
            if model.editSession?.spanID == span.id {
                Task { await model.finishEditing() }
            }
        }
    }

    /// The freshest copy of the moment the app holds. The editor switches
    /// regimes off the span it's given — a Stop or Re-Open inside the
    /// sheet must reach it, which the presenting snapshot never would.
    /// Running spans live in `activeTimers`; finished ones in whichever
    /// history window loaded them. A stop the history hasn't reloaded yet
    /// falls back to the snapshot, which the editor already reads as
    /// "stop landed" (running, but gone from `activeTimers`).
    private func live(_ span: TimeSpan) -> TimeSpan {
        if let running = model.activeTimers.first(where: { $0.id == span.id }) {
            return running
        }
        let history = model.history
        return history.spans.first { $0.id == span.id }
            ?? history.rangeSpans.first { $0.id == span.id }
            ?? span
    }
}

/// One presentation of the moment sheet. Its own identity, not the span's:
/// New Timer re-anchors the open sheet onto another span, which must not
/// read as a new presentation.
struct MomentEditRequest: Identifiable {
    let id = UUID()
    var span: TimeSpan
}
#endif

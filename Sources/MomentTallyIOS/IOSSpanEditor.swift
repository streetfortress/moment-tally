#if os(iOS)
import SwiftUI
import MomentTallyCore
import MomentTallyKit

/// The touch editor for a running timespan (#124): the popover's in-place
/// editor as a sheet — same shared `SpanEditSession` drafts, same commit
/// funnel (`commitEditSession`), so an edit started here survives the sheet
/// and resumes anywhere. Row delete/reorder use the native list idioms the
/// popover expresses with hover grips.
package struct IOSSpanEditorSheet: View {
    @Environment(AppModel.self) private var model

    package init() {}

    package var body: some View {
        NavigationStack {
            if let session = model.editSession {
                editor(session)
            } else {
                // The session died under the sheet (a sync refresh dropping
                // the span, say); nothing to edit.
                ContentUnavailableView(String(localized: .spanEditorNothingToEdit),
                                       systemImage: "circle.dashed")
            }
        }
    }

    private func editor(_ session: SpanEditSession) -> some View {
        @Bindable var session = session
        return Form {
            MarkRowsSection(rows: $session.tagDrafts) { commit() }
            Section(String(localized: .spanEditorNote)) {
                TextField(String(localized: .commonAddANote), text: $session.noteDraft, axis: .vertical)
                    .lineLimit(1...4)
                    .onSubmit { commit() }
            }
        }
        .navigationTitle(String(localized: .commonEditMoment))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button(String(localized: .commonCancel)) { model.cancelEditing() }
            }
            ToolbarItem(placement: .primaryAction) {
                Button(String(localized: .commonDone)) { Task { await model.finishEditing() } }
                    .disabled(model.isBusy)
            }
            ToolbarItem(placement: .topBarTrailing) {
                EditButton()
            }
        }
    }

    private func commit() {
        Task { await model.commitEditSession() }
    }
}
#endif

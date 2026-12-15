#if os(iOS)
import SwiftUI
import MomentTallyCore

/// The touch editors' "Marks" form section: one row per mark (swatch, key
/// in a fixed lane, colon, value), swipe to delete, Edit-mode reorder, and
/// an Add Mark row. Shared by every moment editor sheet — the running
/// timer's (`IOSSpanEditorSheet`) and the Log and Calendar's
/// (`TimeSpanEditorView`) — so they read as one form.
package struct MarkRowsSection: View {
    @Environment(AppModel.self) private var model
    @Binding private var rows: [TagRow]
    /// Runs after a row is removed or moved, and on Return in a field. The
    /// running timer's sheet commits live; the finished editor saves on
    /// Done or teardown and passes nothing.
    private var onCommit: () -> Void
    @FocusState private var focusedValueRow: UUID?

    package init(rows: Binding<[TagRow]>, onCommit: @escaping () -> Void = {}) {
        _rows = rows
        self.onCommit = onCommit
    }

    package var body: some View {
        Section(String(localized: .commonMarks)) {
            ForEach($rows) { $tag in
                HStack(spacing: 8) {
                    TagColorPicker(key: tag.key, value: tag.value)
                    TextField(String(localized: .commonKey), text: $tag.key)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .frame(width: LabelEditorStyle.keyFieldWidth)
                        // The separator starts under the key, as in the
                        // Tally editor, not under the value field the list
                        // picks on its own.
                        .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
                        .onSubmit(onCommit)
                    Text(verbatim: ":").foregroundStyle(.secondary)
                    TextField(String(localized: .commonValue), text: $tag.value)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .focused($focusedValueRow, equals: tag.id)
                        .onSubmit(onCommit)
                }
            }
            .onDelete { offsets in
                rows.remove(atOffsets: offsets)
                onCommit()
            }
            .onMove { from, to in
                rows.move(fromOffsets: from, toOffset: to)
                onCommit()
            }
            Button(String(localized: .commonAddMark), systemImage: "plus") {
                rows.append(TagRow())
            }
        }
        // A start that left a value blank (`deliverable:`, #255) opens its
        // editor asking for that value. Deferred a runloop hop: a
        // @FocusState write during the appearance pass is dropped (#162).
        .onAppear {
            guard model.wantsValueFocusOnEditorAppear else { return }
            model.wantsValueFocusOnEditorAppear = false
            guard let target = rows.first(where: {
                !$0.key.trimmingCharacters(in: .whitespaces).isEmpty
                    && $0.value.trimmingCharacters(in: .whitespaces).isEmpty
            }) else { return }
            DispatchQueue.main.async { focusedValueRow = target.id }
        }
    }
}
#endif

#if os(iOS)
import SwiftUI
import MomentTallyCore

/// The touch editor's "Marks" form section: one row per mark (swatch, key
/// in a fixed lane, colon, value), a swipe to reveal Delete, press and hold to drag
/// a row, and an Add Mark row. The one moment editor (`TimeSpanEditorView`)
/// uses it in both regimes, wherever it is presented — the Log, the
/// Calendar, the launcher (#404).
package struct MarkRowsSection: View {
    @Binding private var rows: [TagRow]

    package init(rows: Binding<[TagRow]>) {
        _rows = rows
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
                    Text(verbatim: ":").foregroundStyle(.secondary)
                    TextField(String(localized: .commonValue), text: $tag.value)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                }
                // A swipe only reveals Delete; the row goes on a tap of it.
                // A full swipe deleted on the drag alone, too easily done
                // in a form whose rows are text fields. Custom swipe actions
                // replace the swipe `onDelete` makes; `onDelete` stays for
                // the edit mode's delete handles (Rearrange Marks).
                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                    Button(String(localized: .commonDelete), systemImage: "trash",
                           role: .destructive) {
                        rows.removeAll { $0.id == tag.id }
                    }
                }
            }
            .onDelete { offsets in
                rows.remove(atOffsets: offsets)
            }
            .onMove { from, to in
                rows.move(fromOffsets: from, toOffset: to)
            }
            Button(String(localized: .commonAddMark), systemImage: "plus") {
                rows.append(TagRow())
            }
        }
    }
}

/// Turns the editor form's edit mode on and off, which shows the mark rows'
/// delete and move handles (#404). Swipe and press-and-hold already do both,
/// so this is the discoverable path, not the main one: it sits with the
/// editor's actions below the note, where the toolbar's Edit button used to
/// crowd Cancel, the title and Done. The editor shows it only when there is
/// an order to change — two marks or more — or while the mode is on, so a
/// delete down to one mark never strands the handles.
package struct RearrangeMarksButton: View {
    @Binding private var editMode: EditMode

    package init(editMode: Binding<EditMode>) {
        _editMode = editMode
    }

    package static func isOffered(markCount: Int, editMode: EditMode) -> Bool {
        markCount > 1 || editMode.isEditing
    }

    package var body: some View {
        let editing = editMode.isEditing
        Button(editing ? String(localized: .markRowsDoneRearranging)
                       : String(localized: .markRowsRearrange),
               systemImage: editing ? "checkmark" : "arrow.up.arrow.down") {
            withAnimation(.spring) {
                editMode = editing ? .inactive : .active
            }
        }
    }
}
#endif

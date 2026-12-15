#if os(iOS)
import SwiftUI
import MomentTallyCore
import MomentTallyKit

/// One value's moments in the Marks flow, newest first: the date and
/// duration on one line, then the moment's *other* marks (what tells the
/// moments of a widely shared value apart, #223) and its note. A tap opens
/// the moment's editor as a sheet (a long-press offers the Log); Select
/// turns on the standard checks and a
/// bottom bar that moves the picked moments. Running moments can't move
/// (`TagReviewModel.movableMatches`) and never select.
struct IOSMarkValueView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openAppSection) private var openAppSection
    @Environment(\.editSpan) private var editSpan
    let key: String
    let value: String

    @State private var editMode: EditMode = .inactive
    @State private var selection = Set<Int>()
    @State private var moving: MoveRequest?

    private var isSelecting: Bool { editMode.isEditing }

    var body: some View {
        let moments = model.review.matches(key: key, value: value)
            .sorted { $0.start > $1.start }
        List(selection: $selection) {
            if model.colorTagsByValue && !value.isEmpty {
                Section {
                    LabeledContent(String(localized: .commonColor)) {
                        TagColorPicker(key: key, value: value)
                    }
                }
            }
            Section {
                ForEach(moments) { span in
                    momentRow(span)
                        .tag(span.id)
                        .selectionDisabled(span.isRunning)
                }
            } header: {
                Text(summary(moments))
                    .textCase(nil)
            }
        }
        .overlay {
            // Every moment moved or edited away from this value — what an
            // edit in the moment sheet or another tab can leave behind.
            if moments.isEmpty && !model.review.isScanning {
                ContentUnavailableView(String(localized: .markValueNoMoments),
                                       systemImage: "tag.slash",
                                       description: Text(.markValueNoMomentInThis(key, value)))
            }
        }
        .environment(\.editMode, $editMode)
        .navigationTitle(value.isEmpty ? "(no value)" : value)
        .navigationBarTitleDisplayMode(.large)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button(isSelecting ? String(localized: .commonDone) : String(localized: .markValueSelect)) {
                    withAnimation(.snappy) {
                        editMode = isSelecting ? .inactive : .active
                        if !isSelecting { selection.removeAll() }
                    }
                }
                .fontWeight(isSelecting ? .semibold : .regular)
            }
        }
        .safeAreaInset(edge: .bottom) {
            if isSelecting {
                selectionBar(moments)
            }
        }
        .sheet(item: $moving) { request in
            IOSMarkMoveSheet(request: request) {
                // Staged: leave select mode, the picked moments are on
                // their way.
                selection.removeAll()
                editMode = .inactive
            }
            .environment(model)
        }
        .rescansMarksWhenStale()
        .stagedChangesBar(hidden: isSelecting)
    }

    /// "6 moments · 3h 0m", with the pick count while selecting.
    private func summary(_ moments: [TimeSpan]) -> String {
        let seconds = moments.reduce(0) { $0 + max(0, ($1.end ?? Date()).timeIntervalSince($1.start)) }
        var text = String(localized: .commonMomentCount(moments.count)) + " · \(formatDuration(seconds)) · \(key)"
        if isSelecting { text += " · " + String(localized: .markValueSelected(selection.count)) }
        return text
    }

    private func momentRow(_ span: TimeSpan) -> some View {
        let others = span.labels.filter { $0.key != key || $0.value != value }
        return Button {
            guard !isSelecting else { return }
            if let editSpan {
                editSpan(span)
            } else {
                showInLog(span)
            }
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline) {
                    Text(span.start.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated)
                        .day().hour().minute()))
                        .lineLimit(1)
                    Spacer(minLength: 8)
                    Text(span.isRunning ? "running" : formatDuration(span.durationSeconds))
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                if !others.isEmpty {
                    FlowLayout(spacing: 4) {
                        ForEach(others, id: \.self) { tag in
                            TagPill(key: tag.key, value: tag.value,
                                    color: model.tagColor(for: tag.key, value: tag.value))
                        }
                    }
                }
                if !span.note.isEmpty {
                    Text(span.note)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint(isSelecting ? "" : String(localized: .markValueEditsTheMoment))
        // The Log shows the moment among its neighbours; the sheet doesn't.
        .contextMenu {
            Button(String(localized: .markValueEditInLog), systemImage: "list.bullet.rectangle") {
                showInLog(span)
            }
        }
    }

    private func showInLog(_ span: TimeSpan) {
        model.history.requestLog(editing: span)
        openAppSection(.log)
    }

    private func selectionBar(_ moments: [TimeSpan]) -> some View {
        let movable = moments.filter { !$0.isRunning }.map(\.id)
        let allPicked = !movable.isEmpty && Set(movable).isSubset(of: selection)
        return HStack {
            Button(allPicked ? String(localized: .markValueDeselectAll) : String(localized: .markValueSelectAll)) {
                selection = allPicked ? [] : Set(movable)
            }
            .disabled(movable.isEmpty)
            Spacer()
            Button {
                moving = MoveRequest(key: key, value: value, spanIDs: selection.sorted())
            } label: {
                Text(selection.isEmpty ? String(localized: .commonMove2)
                     : String(localized: .markValueMove(selection.count)))
                    .fontWeight(.semibold)
            }
            .disabled(selection.isEmpty)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .background(.bar)
    }
}
#endif

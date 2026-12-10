#if os(iOS)
import SwiftUI
import MomentTallyCore
import MomentTallyKit

/// One key's values in the Marks flow, most-used first. A value swipes to
/// Rename (respell it under this key) or Move… (another key, or another
/// value — the merge that fixes a typo); tapping it opens its moments.
/// The key itself renames from the toolbar. Every action stages.
struct IOSMarkKeyView: View {
    @Environment(AppModel.self) private var model
    let key: String

    @State private var renaming: RenameTarget?
    @State private var newSpelling = ""
    @State private var moving: MoveRequest?

    /// What the rename alert respells: a value of this key, or (nil) the
    /// key itself.
    private struct RenameTarget: Identifiable {
        let value: String?
        var id: String { value ?? "\u{1F}key" }
    }

    var body: some View {
        let stat = model.review.keyStats.first { $0.key == key }
        List {
            Section {
                ForEach(stat?.values ?? []) { value in
                    NavigationLink(value: MarksRoute.value(key: key, value: value.value)) {
                        valueRow(value)
                    }
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                        Button("Move…", systemImage: "arrow.turn.up.right") {
                            moving = MoveRequest(key: key, value: value.value, spanIDs: nil)
                        }
                        .tint(.accentColor)
                        Button("Rename", systemImage: "pencil") {
                            newSpelling = value.value
                            renaming = RenameTarget(value: value.value)
                        }
                        .tint(.gray)
                    }
                    .contextMenu {
                        Button("Rename…", systemImage: "pencil") {
                            newSpelling = value.value
                            renaming = RenameTarget(value: value.value)
                        }
                        Button("Move…", systemImage: "arrow.turn.up.right") {
                            moving = MoveRequest(key: key, value: value.value, spanIDs: nil)
                        }
                    }
                }
            } header: {
                if let stat {
                    Text("\(stat.values.count) \(stat.values.count == 1 ? "value" : "values") · \(stat.spanCount) moments · \(formatDuration(stat.seconds))")
                        .textCase(nil)
                }
            } footer: {
                Text("Swipe a value to rename it or move it to another key or value. Tap it to pick moments.")
            }
        }
        .overlay {
            if stat == nil {
                ContentUnavailableView("No “\(key)” Marks", systemImage: "tag.slash",
                                       description: Text("Nothing in the scanned range carries this key."))
            }
        }
        .navigationTitle(key)
        .navigationBarTitleDisplayMode(.large)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Rename Key", systemImage: "pencil") {
                    newSpelling = key
                    renaming = RenameTarget(value: nil)
                }
            }
        }
        .alert(renaming?.value == nil ? "Rename Key" : "Rename Value",
               isPresented: Binding(get: { renaming != nil },
                                    set: { if !$0 { renaming = nil } }),
               presenting: renaming) { target in
            TextField(target.value == nil ? "Key" : "Value", text: $newSpelling)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            Button("Cancel", role: .cancel) {}
            Button("Stage") { stage(target) }
        } message: { target in
            Text(renameMessage(target))
        }
        .sheet(item: $moving) { request in
            IOSMarkMoveSheet(request: request)
                .environment(model)
        }
        .rescansMarksWhenStale()
        .stagedChangesBar()
    }

    private func valueRow(_ value: ValueStat) -> some View {
        HStack(spacing: 12) {
            Circle()
                .fill(model.tagColor(for: key, value: value.value))
                .frame(width: 10, height: 10)
            Text(value.value.isEmpty ? "(no value)" : value.value)
                .foregroundStyle(value.value.isEmpty ? .secondary : .primary)
                .lineLimit(1)
            Spacer(minLength: 8)
            Text("\(value.count) · \(formatDuration(value.seconds))")
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .accessibilityElement(children: .combine)
    }

    /// The blast radius, said before staging: running moments and moments
    /// outside the scanned range keep the old spelling.
    private func renameMessage(_ target: RenameTarget) -> String {
        let count = model.review.movableMatches(key: key, value: target.value).count
        let moments = "\(count) \(count == 1 ? "moment" : "moments")"
        return target.value == nil
            ? "Stages a rewrite of \(moments) to the new key. Moments outside the scanned range keep “\(key)”."
            : "Stages a rewrite of \(moments) carrying “\(key): \(target.value ?? "")”. Moments outside the scanned range keep it."
    }

    private func stage(_ target: RenameTarget) {
        let spelling = newSpelling.trimmingCharacters(in: .whitespaces)
        if let value = target.value {
            guard !spelling.isEmpty || !value.isEmpty, spelling != value else { return }
            model.review.stage(StagedChange(fromKey: key, fromValue: value,
                                            toKey: key, toValue: spelling, spanIDs: nil))
        } else {
            let normalized = normalizeKey(spelling)
            guard !normalized.isEmpty, normalized != key else { return }
            model.review.stage(StagedChange(fromKey: key, fromValue: nil,
                                            toKey: normalized, toValue: nil, spanIDs: nil))
        }
    }
}

/// What a Move… sheet moves: every moment of a value (`spanIDs` nil), or
/// the picked ones.
struct MoveRequest: Identifiable {
    let key: String
    let value: String
    let spanIDs: [Int]?
    var id: String { "\(key)\u{1F}\(value)\u{1F}\(spanIDs?.map(String.init).joined(separator: ",") ?? "all")" }
}
#endif

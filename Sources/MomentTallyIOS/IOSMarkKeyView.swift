#if os(iOS)
import SwiftUI
import MomentTallyCore
import MomentTallyKit

/// One key's values in the Marks flow, most-used first. A value swipes to
/// Move (a new spelling under this key, another key, or another value —
/// the merge that fixes a typo); tapping it opens its moments. Move is
/// the one value action (#340): its sheet types a respelling as readily
/// as a rename alert did, and offers the existing values as taps. The key
/// itself renames from the toolbar. Every action stages.
struct IOSMarkKeyView: View {
    @Environment(AppModel.self) private var model
    let key: String

    @State private var renamingKey = false
    @State private var newSpelling = ""
    @State private var moving: MoveRequest?

    var body: some View {
        let stat = model.review.keyStats.first { $0.key == key }
        List {
            Section {
                ForEach(stat?.values ?? []) { value in
                    NavigationLink(value: MarksRoute.value(key: key, value: value.value)) {
                        valueRow(value)
                    }
                    .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                        Button("Move", systemImage: "arrow.turn.up.right") {
                            moving = MoveRequest(key: key, value: value.value, spanIDs: nil)
                        }
                        .tint(.accentColor)
                    }
                    .contextMenu {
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
                Text("Swipe a value to respell it or move it to another key or value. Tap it to pick moments.")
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
                    renamingKey = true
                }
            }
        }
        .alert("Rename Key", isPresented: $renamingKey) {
            TextField("Key", text: $newSpelling)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            Button("Cancel", role: .cancel) {}
            Button("Stage") { stageKeyRename() }
        } message: {
            Text(keyRenameMessage)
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
    private var keyRenameMessage: String {
        let count = model.review.movableMatches(key: key, value: nil).count
        let moments = "\(count) \(count == 1 ? "moment" : "moments")"
        return "Stages a rewrite of \(moments) to the new key. Moments outside the scanned range keep “\(key)”."
    }

    private func stageKeyRename() {
        let normalized = normalizeKey(newSpelling.trimmingCharacters(in: .whitespaces))
        guard !normalized.isEmpty, normalized != key else { return }
        model.review.stage(StagedChange(fromKey: key, fromValue: nil,
                                        toKey: normalized, toValue: nil, spanIDs: nil))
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

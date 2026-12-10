#if os(iOS)
import SwiftUI
import MomentTallyCore
import MomentTallyKit

/// The staged batch, approved as one: each change as a sentence in its
/// labels' real colors (the Mac pane's prose, #69), its target value still
/// editable, the moments it will skip predicted (#229), and Discard. The
/// Approve button applies the batch through `TagReviewModel.applyStaged`,
/// with progress and Cancel while it runs.
struct IOSStagedChangesSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        @Bindable var review = model.review
        NavigationStack {
            List {
                if let notice = review.skipNotice {
                    Section { Text(notice).foregroundStyle(.secondary) }
                }
                if let error = review.errorMessage {
                    Section { Text(error).foregroundStyle(.red) }
                }
                Section {
                    ForEach($review.staged) { $change in
                        changeRow($change)
                    }
                    .onDelete { offsets in
                        for index in offsets { review.discard(review.staged[index].id) }
                    }
                    .deleteDisabled(review.isApplying)
                } footer: {
                    if !review.staged.isEmpty {
                        Text("Rewrites \(momentCount) \(momentCount == 1 ? "moment" : "moments") in the \(review.range.label.lowercased()). Moments outside the range keep their marks.")
                    }
                }
            }
            .overlay {
                if review.staged.isEmpty && !review.isApplying {
                    ContentUnavailableView("Nothing Staged", systemImage: "tray",
                                           description: Text("Move a value or rename a key to stage a change."))
                }
            }
            .safeAreaInset(edge: .bottom) {
                if !review.staged.isEmpty || review.isApplying {
                    approveBar
                }
            }
            .navigationTitle(review.staged.count == 1 ? "1 Staged Change"
                             : "\(review.staged.count) Staged Changes")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                        .disabled(review.isApplying)
                }
            }
        }
        .presentationDetents([.medium, .large])
        .interactiveDismissDisabled(review.isApplying)
    }

    /// Moments the whole batch touches, each counted once.
    private var momentCount: Int {
        Set(model.review.staged.flatMap { model.review.spans(for: $0).map(\.id) }).count
    }

    private var approveBar: some View {
        let review = model.review
        return VStack(spacing: 8) {
            if review.isApplying {
                ProgressView(value: Double(review.renameDone),
                             total: Double(max(1, review.renameTotal))) {
                    Text("Change \(review.applyIndex + 1) of \(review.staged.count)")
                        .font(.footnote)
                }
                Button("Cancel", role: .cancel) { review.cancelApply() }
            } else {
                Button {
                    Task {
                        await review.applyStaged()
                        if review.staged.isEmpty && review.skipNotice == nil { dismiss() }
                    }
                } label: {
                    Text(review.staged.count == 1 ? "Approve Change"
                         : "Approve \(review.staged.count) Changes")
                        .fontWeight(.semibold)
                        .frame(maxWidth: .infinity, minHeight: 34)
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(16)
        .background(.bar)
    }

    private func changeRow(_ change: Binding<StagedChange>) -> some View {
        let review = model.review
        let value = change.wrappedValue
        let count = review.spans(for: value).count
        let total = review.movableMatches(key: value.fromKey, value: value.fromValue).count
        let countText = value.spanIDs == nil ? "\(count)" : "\(count) of \(total)"
        let toKey = review.effectiveTargetKey(of: value)
        let collisions = review.collisions(for: value).count
        return VStack(alignment: .leading, spacing: 8) {
            prose(for: value, count: countText, toKey: toKey)
            if value.toValue != nil {
                TextField("Value", text: Binding(
                    get: { change.wrappedValue.toValue ?? "" },
                    set: { change.wrappedValue.toValue = $0 }))
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(RoundedRectangle(cornerRadius: 8).fill(.fill.tertiary))
                    .disabled(review.isApplying)
            }
            if collisions > 0 {
                Text("\(collisions) already \(collisions == 1 ? "has" : "have") a “\(toKey)” mark — skipped")
                    .font(.footnote)
                    .foregroundStyle(.orange)
            }
        }
        .padding(.vertical, 4)
        .swipeActions {
            Button("Discard", role: .destructive) { review.discard(value.id) }
                .disabled(review.isApplying)
        }
    }

    /// The sentence: "Rename 6 [type: review] to", "Move 2 of 6
    /// [type: invoicing] to [admin]", "Rename key [repo] to [repository]".
    /// The target key may not exist yet; approval creates it in the source
    /// key's color, so it previews that way.
    private func prose(for change: StagedChange, count: String, toKey: String) -> some View {
        let toColor = model.tagDefinitions.contains { $0.key == toKey }
            ? model.tagColor(for: toKey) : model.tagColor(for: change.fromKey)
        let fromValue = change.fromValue.map { $0.isEmpty ? "(no value)" : $0 } ?? ""
        let fromColor = model.tagColor(for: change.fromKey, value: change.fromValue)
        return FlowLayout(spacing: 5) {
            if change.fromValue == nil {
                Text("Rename key")
                TagPill(key: change.fromKey, value: "", color: fromColor)
                Text("to")
                TagPill(key: toKey, value: "", color: toColor)
                Text("(\(count) moments)").foregroundStyle(.secondary)
            } else if toKey == change.fromKey {
                Text("Rename \(count)")
                TagPill(key: change.fromKey, value: fromValue, color: fromColor)
                Text("to")
            } else {
                Text("Move \(count)")
                TagPill(key: change.fromKey, value: fromValue, color: fromColor)
                Text("to")
                TagPill(key: toKey, value: "", color: toColor)
            }
        }
        .font(.subheadline)
    }
}

/// The bar under every Marks screen while anything is staged: the count,
/// a reminder that nothing is written yet, and the way to the approval
/// sheet.
private struct StagedChangesBar: ViewModifier {
    @Environment(AppModel.self) private var model
    var hidden: Bool
    @State private var showSheet = false

    func body(content: Content) -> some View {
        content
            .safeAreaInset(edge: .bottom) {
                let count = model.review.staged.count
                if count > 0 && !hidden {
                    Button {
                        showSheet = true
                    } label: {
                        HStack(spacing: 12) {
                            Text("\(count)")
                                .font(.subheadline.weight(.bold).monospacedDigit())
                                .foregroundStyle(.white)
                                .frame(minWidth: 26, minHeight: 26)
                                .background(Circle().fill(.tint))
                            VStack(alignment: .leading, spacing: 1) {
                                Text(count == 1 ? "1 change staged" : "\(count) changes staged")
                                    .font(.subheadline.weight(.semibold))
                                Text("Nothing is written until you approve")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 8)
                            Text("Review")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 8)
                                .background(Capsule().fill(.tint))
                        }
                        .padding(.leading, 14)
                        .padding(.trailing, 10)
                        .padding(.vertical, 10)
                        .modifier(BarSurface())
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.primary)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 8)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .accessibilityLabel("\(count) staged \(count == 1 ? "change" : "changes")")
                    .accessibilityHint("Reviews and approves the staged changes")
                }
            }
            .animation(.snappy, value: model.review.staged.count)
            .sheet(isPresented: $showSheet) {
                IOSStagedChangesSheet()
                    .environment(model)
            }
    }
}

/// Liquid Glass where the OS has it (iOS 26), a material capsule with a
/// soft shadow before that.
private struct BarSurface: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.glassEffect(.regular, in: .capsule)
        } else {
            content
                .background(.regularMaterial, in: Capsule())
                .shadow(color: .black.opacity(0.12), radius: 12, y: 4)
        }
    }
}

extension View {
    /// The staged-changes bar under a Marks screen; `hidden` while the
    /// screen's own bottom bar (selection) has the space.
    func stagedChangesBar(hidden: Bool = false) -> some View {
        modifier(StagedChangesBar(hidden: hidden))
    }
}
#endif

#if os(iOS)
import SwiftUI
import MomentTallyCore
import MomentTallyKit

/// Stages a move — the touch form of the Mac's drag onto a key or value
/// row (#184). Pick the target key (an existing one, or type a new one)
/// and the value the moments land on: the same spelling by default, or one
/// of the key's existing values — the merge that folds a typo into its
/// right spelling. Nothing is written until the staged batch is approved.
struct IOSMarkMoveSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let request: MoveRequest
    var onStaged: () -> Void = {}

    @State private var toKey: String
    @State private var toValue: String

    init(request: MoveRequest, onStaged: @escaping () -> Void = {}) {
        self.request = request
        self.onStaged = onStaged
        _toKey = State(initialValue: request.key)
        _toValue = State(initialValue: request.value)
    }

    private var normalizedKey: String { normalizeKey(toKey) }
    private var trimmedValue: String { toValue.trimmingCharacters(in: .whitespaces) }

    /// Every key the scan saw plus every defined one.
    private var keys: [String] {
        Set(model.review.keyStats.map(\.key) + model.tagDefinitions.map(\.key)).sorted()
    }

    /// The target key's existing values, most-used first — merge targets.
    private var values: [String] {
        (model.review.keyStats.first { $0.key == normalizedKey }?.values ?? [])
            .map(\.value)
            .filter { !$0.isEmpty && !($0 == request.value && normalizedKey == request.key) }
    }

    private var count: Int {
        let all = model.review.movableMatches(key: request.key, value: request.value)
        guard let ids = request.spanIDs else { return all.count }
        return all.filter { ids.contains($0.id) }.count
    }

    private var isNoOp: Bool {
        normalizedKey == request.key && trimmedValue == request.value
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack(spacing: 6) {
                        Text(.markMoveMoveMarked(count))
                        TagPill(key: request.key, value: request.value,
                                color: model.tagColor(for: request.key, value: request.value))
                    }
                }
                Section(String(localized: .markMoveToKey)) {
                    HStack {
                        TextField(String(localized: .commonKey), text: $toKey)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        Menu {
                            ForEach(keys, id: \.self) { key in
                                Button(key) { toKey = key }
                            }
                        } label: {
                            Label(String(localized: .markMoveExistingKeys), systemImage: "chevron.up.chevron.down")
                                .labelStyle(.iconOnly)
                        }
                    }
                }
                Section {
                    TextField(String(localized: .commonValue), text: $toValue)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    if !values.isEmpty {
                        FlowLayout(spacing: 6) {
                            ForEach(values, id: \.self) { value in
                                Button {
                                    toValue = value
                                } label: {
                                    // The key is the field above: the pill
                                    // shows the value alone.
                                    TagPill(key: value, value: "",
                                            color: model.tagColor(for: normalizedKey, value: value))
                                        .overlay {
                                            if value == trimmedValue {
                                                Capsule().strokeBorder(.primary, lineWidth: 1.5)
                                            }
                                        }
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel(String(localized: .markMoveUse(value)))
                            }
                        }
                        .padding(.vertical, 4)
                    }
                } header: {
                    Text(.commonValue)
                } footer: {
                    Text(footer)
                }
            }
            .navigationTitle(String(localized: .commonMove))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(String(localized: .commonCancel)) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(String(localized: .commonStage)) { stage() }
                        .disabled(normalizedKey.isEmpty || isNoOp || count == 0)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private var footer: String {
        if isNoOp { return String(localized: .markMovePickAnotherKeyOr) }
        let existing = model.review.keyStats.first { $0.key == normalizedKey }?
            .values.contains { $0.value == trimmedValue } ?? false
        if existing {
            return String(localized: .markMoveMergesIntoWhichAlready(normalizedKey, trimmedValue))
        }
        return model.tagDefinitions.contains { $0.key == normalizedKey }
            ? String(localized: .markMoveANewValueUnder(normalizedKey))
            : String(localized: .markMoveCreatesTheKeyOn(normalizedKey))
    }

    private func stage() {
        model.review.stage(StagedChange(fromKey: request.key, fromValue: request.value,
                                        toKey: normalizedKey, toValue: trimmedValue,
                                        spanIDs: request.spanIDs))
        onStaged()
        dismiss()
    }
}
#endif

#if os(iOS)
import SwiftUI
import MomentTallyCore
import MomentTallyKit

/// Page 6, "Create your first Tallies": the four persona cards of
/// `WalkthroughPersona`, each tapping open an editor sheet that creates a
/// *real* tally — the walkthrough's one page that writes into the user's
/// data. The Mac's inline editor and hover-revealed chips become a sheet
/// and always-visible chips; the write path (`WalkthroughModel.saveTally`)
/// is the Mac's own, from the kit.
///
/// On `replay` the cards are exhibits: no editor opens (re-adding a
/// persona to a configured account would duplicate tallies — the dedupe is
/// name-based only).
struct IOSStarterTalliesPage: View {
    @Environment(AppModel.self) private var model
    @Bindable var walkthrough: WalkthroughModel
    var replay = false

    @State private var editing: WalkthroughPersona?

    var body: some View {
        IOSWalkthroughPage(page: .create,
                           title: replay ? "Starter Tallies" : String(localized: .starterTalliesCreateYourFirstTallies),
                           subtitle: replay
                               ? String(localized: .starterTalliesFourWaysPeopleRun)
                               : String(localized: .starterTalliesFourWaysPeopleRunMomentTally)) {
            VStack(alignment: .leading, spacing: 12) {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 250), spacing: 12, alignment: .top)],
                          spacing: 12) {
                    ForEach(WalkthroughPersona.all) { persona in
                        card(for: persona)
                    }
                }
                Text(replay
                     ? String(localized: .starterTalliesYourTalliesStayAs)
                     : String(localized: .starterTalliesYouCanAddAs))
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
        }
        .sheet(item: $editing) { persona in
            IOSStarterTallyEditor(walkthrough: walkthrough, persona: persona)
                .environment(model)
        }
    }

    private func card(for persona: WalkthroughPersona) -> some View {
        let set = walkthrough.createdSet(for: persona, in: model)
        return Button {
            guard !replay else { return }
            editing = persona
        } label: {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: persona.symbol)
                    .font(.title3)
                    .foregroundStyle(.tint)
                    .frame(width: 28)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 6) {
                    Text(set?.name ?? persona.name)
                        .font(.body.weight(.medium))
                        .foregroundStyle(.primary)
                    FlowLayout(spacing: 4) {
                        if let set {
                            // An added card mirrors what the user made, in
                            // their palette — not the example it started from.
                            ForEach(set.tags) { row in
                                TagPill(key: row.key, value: row.value,
                                        color: model.tagColor(for: row.key,
                                                              value: row.value.isEmpty ? nil : row.value))
                            }
                        } else {
                            ForEach(persona.rows, id: \.key) { row in
                                TagPill(key: row.key, value: row.example ?? "",
                                        color: WalkthroughModel.color(key: row.key,
                                                                      value: row.example ?? ""))
                            }
                        }
                    }
                    FlowLayout(spacing: 4) {
                        if let set {
                            ForEach(model.quickLabels(for: set)) { row in
                                quickChip(row.value.isEmpty ? row.key : row.value,
                                          color: model.tagColor(for: row.key,
                                                                value: row.value.isEmpty ? nil : row.value))
                            }
                        } else {
                            ForEach(Array(persona.quickLabels.enumerated()), id: \.offset) { _, quick in
                                quickChip(quick.value,
                                          color: WalkthroughModel.color(key: quick.key, value: quick.value))
                            }
                        }
                    }
                }
                Spacer(minLength: 0)
                if !replay {
                    Image(systemName: set != nil ? "checkmark.circle.fill" : "plus.circle")
                        .font(.title3)
                        .foregroundStyle(set != nil ? AnyShapeStyle(.green) : AnyShapeStyle(.tint))
                        .accessibilityHidden(true)
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .contentShape(Rectangle())
            .background(.fill.quaternary, in: RoundedRectangle(cornerRadius: 14))
        }
        .buttonStyle(.plain)
        .disabled(replay)
        .accessibilityElement(children: .combine)
        .accessibilityValue(set != nil ? String(localized: .starterTalliesAdded) : "")
        .accessibilityHint(replay ? "" : (set != nil ? String(localized: .starterTalliesEditsThisTally) : String(localized: .starterTalliesCreatesThisTally)))
    }

    /// A non-interactive rendition of the launcher's quick-mark chip.
    private func quickChip(_ text: String, color: Color) -> some View {
        Text(verbatim: "+\(text)")
            .font(.caption2)
            .foregroundStyle(.primary)
            .lineLimit(1)
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .overlay(Capsule().strokeBorder(color))
    }
}

/// The persona editor as a sheet: name, the tally's marks, its quick marks
/// — each row a swatch, key, and value, free to retype, remove, or extend.
/// Add refuses only a value with no key (outlined red) or an empty draft;
/// a blank value is a valueless mark, which the tally prompts for at start.
private struct IOSStarterTallyEditor: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Bindable var walkthrough: WalkthroughModel
    let persona: WalkthroughPersona

    @State private var name = ""
    @State private var rows: [StarterTallyRow] = []
    @State private var quickRows: [StarterTallyRow] = []
    @State private var seeded = false
    /// Rows flagged by a refused Add — outlined until their key is filled.
    @State private var invalidRows: Set<UUID> = []
    @State private var refusals = 0

    private var isEditing: Bool { walkthrough.createdSet(for: persona, in: model) != nil }
    private var trimmedName: String { name.trimmingCharacters(in: .whitespaces) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField(String(localized: .starterTalliesTallyName), text: $name, prompt: Text(persona.nameHint))
                        .font(.body.weight(.medium))
                } footer: {
                    if trimmedName.isEmpty {
                        Button(String(localized: .starterTalliesUse(persona.nameExample))) { name = persona.nameExample }
                            .font(.footnote)
                    }
                }
                Section {
                    ForEach($rows) { $row in
                        rowEditor($row)
                    }
                    .onDelete { rows.remove(atOffsets: $0) }
                    Button(String(localized: .commonAddMark), systemImage: "plus") {
                        rows.append(StarterTallyRow(key: "", value: "",
                                                    color: WalkthroughModel.keyColor("")))
                    }
                } header: {
                    Text(.commonMarks)
                } footer: {
                    VStack(alignment: .leading, spacing: 4) {
                        if rows.contains(where: { $0.example != nil && $0.trimmedValue.isEmpty }) {
                            Text(.starterTalliesTheGreyValuesAre)
                        }
                        if rows.contains(where: \.valueless) {
                            Text(.starterTalliesBlankMarkValuesAre)
                        }
                    }
                }
                Section {
                    ForEach($quickRows) { $row in
                        rowEditor($row)
                    }
                    .onDelete { quickRows.remove(atOffsets: $0) }
                    Button(String(localized: .starterTalliesAddQuickMark), systemImage: "plus") {
                        quickRows.append(StarterTallyRow(
                            key: WalkthroughPersona.quickKey, value: "",
                            color: WalkthroughModel.keyColor(WalkthroughPersona.quickKey)))
                    }
                } header: {
                    Text(.starterTalliesQuickMarks)
                } footer: {
                    Text(.starterTalliesOfferedOnTheTallys)
                }
            }
            .navigationTitle(persona.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(String(localized: .commonCancel)) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(isEditing ? String(localized: .starterTalliesSave) : String(localized: .starterTalliesAdd), action: add)
                        .disabled(trimmedName.isEmpty)
                }
            }
            .sensoryFeedback(.error, trigger: refusals)
        }
        .onAppear(perform: seed)
    }

    private func rowEditor(_ row: Binding<StarterTallyRow>) -> some View {
        let flagged = invalidRows.contains(row.wrappedValue.id)
            && row.wrappedValue.trimmedKey.isEmpty
        return HStack(spacing: 8) {
            ColorPicker(String(localized: .commonColor), selection: row.color, supportsOpacity: false)
                .labelsHidden()
            TextField(String(localized: .commonKey2), text: row.key)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .frame(width: LabelEditorStyle.keyFieldWidth)
                .padding(.horizontal, 4)
                .overlay(RoundedRectangle(cornerRadius: 5)
                    .strokeBorder(.red, lineWidth: 1)
                    .opacity(flagged ? 1 : 0))
            Text(verbatim: ":").foregroundStyle(.secondary)
            TextField(String(localized: .commonValue2), text: row.value,
                      prompt: row.wrappedValue.example.map { Text($0) })
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
        }
    }

    private func seed() {
        guard !seeded else { return }
        seeded = true
        (name, rows, quickRows) = walkthrough.seedDrafts(for: persona, in: model)
    }

    private func add() {
        let keptRows = rows.filter { !$0.isBlank }
        let keptQuick = quickRows.filter { !$0.isBlank }
        let refused = (keptRows + keptQuick).filter(\.missingKey)
        guard refused.isEmpty, !(keptRows.isEmpty && keptQuick.isEmpty) else {
            invalidRows.formUnion(refused.map(\.id))
            refusals += 1
            return
        }
        walkthrough.saveTally(for: persona, name: trimmedName, rows: keptRows,
                              quickRows: keptQuick, in: model)
        dismiss()
    }
}
#endif

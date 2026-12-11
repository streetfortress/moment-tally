import SwiftUI
import MomentTallyCore

/// One editable label row in the create page's persona editor — the
/// popover editor's key/value rows plus a color swatch, with the persona's
/// example as placeholder on seeded rows. Shared by both shells' editors so
/// the refusal rules (below) stay one set of rules.
package struct StarterTallyRow: Identifiable {
    package let id = UUID()
    package var key: String
    package var value: String
    package var color: Color
    package var example: String?

    package init(key: String, value: String, color: Color, example: String? = nil) {
        self.key = key
        self.value = value
        self.color = color
        self.example = example
    }

    package var trimmedKey: String { key.trimmingCharacters(in: .whitespaces) }
    package var trimmedValue: String { value.trimmingCharacters(in: .whitespaces) }
    /// Nothing typed at all — silently dropped on add, like an unused
    /// "Add Mark" click.
    package var isBlank: Bool { trimmedKey.isEmpty && trimmedValue.isEmpty }
    /// A value with no key can't become a label — the one refusal left.
    package var missingKey: Bool { trimmedKey.isEmpty && !trimmedValue.isEmpty }
    /// A key with no value is legal: the set prompts for the value on
    /// every start (the concept page's deliverable: workflow) — worth a
    /// heads-up in the editor, not a refusal.
    package var valueless: Bool { !trimmedKey.isEmpty && trimmedValue.isEmpty }
}

/// The create page's one write path into the user's data: seed an editor
/// from a persona (or from the set it already made), and save the edited
/// rows back as a real tally. Both shells' create pages call these, so a
/// tally made on the iPhone and one made on the Mac are the same tally.
extension WalkthroughModel {
    /// The real set behind an already-added persona, if it still exists —
    /// from the shared model, so it survives paging away and back. Added
    /// cards display this set's actual labels (not the persona examples),
    /// and reopening one edits it in place.
    package func createdSet(for persona: WalkthroughPersona, in model: AppModel) -> TagSet? {
        guard let created = createdSets.first(where: { $0.personaID == persona.id })
        else { return nil }
        return model.tagSets.first { $0.id == created.setID }
    }

    /// The editor's starting drafts. Edit mode mirrors the set the user
    /// already made, in their own palette. A fresh persona starts with a
    /// blank name on purpose — the prompt is a directive hint ("Pick
    /// something readable like …"), and Add stays disabled until the user
    /// names the set themselves.
    package func seedDrafts(for persona: WalkthroughPersona, in model: AppModel)
        -> (name: String, rows: [StarterTallyRow], quickRows: [StarterTallyRow]) {
        if let set = createdSet(for: persona, in: model) {
            let palette = { (row: TagRow) in
                StarterTallyRow(key: row.key, value: row.value,
                                color: model.tagColor(for: row.key,
                                                      value: row.value.isEmpty ? nil : row.value))
            }
            return (set.name, set.tags.map(palette), model.quickLabels(for: set).map(palette))
        }
        // Swatches start on the walkthrough's color for the example, so
        // the editor matches the card the user just picked; quick-label
        // seeds prefer a color the user's palette already has.
        let rows = persona.rows.map {
            StarterTallyRow(key: $0.key, value: "",
                            color: Self.color(key: $0.key, value: $0.example ?? ""),
                            example: $0.example)
        }
        let quickRows = persona.quickLabels.map { quick in
            StarterTallyRow(key: quick.key, value: quick.value,
                            color: model.valueColor(key: quick.key, value: quick.value)
                                ?? Self.color(key: quick.key, value: quick.value))
        }
        return ("", rows, quickRows)
    }

    /// Create — or, for an already-added persona, update — the real set.
    /// `rows` and `quickRows` arrive filtered (no blank or keyless rows) and
    /// `name` resolved; refusals are the caller's to show. Chosen colors go
    /// through the model's per-value color store.
    @discardableResult
    package func saveTally(for persona: WalkthroughPersona, name: String,
                           rows: [StarterTallyRow], quickRows: [StarterTallyRow],
                           in model: AppModel) -> TagSet {
        let tags = rows.map { TagRow(key: $0.trimmedKey, value: $0.trimmedValue) }
        let quickTags = quickRows.map { TagRow(key: $0.trimmedKey, value: $0.trimmedValue) }
        // Chosen colors — a valueless row has no pair to color; the value
        // arrives at start time. (Edit-mode swatches were seeded from the
        // palette, so an untouched swatch writes back its own color.)
        for row in rows + quickRows where !row.trimmedValue.isEmpty {
            model.setValueColor(key: row.trimmedKey, value: row.trimmedValue,
                                color: row.color)
        }
        let set: TagSet
        if let existing = createdSet(for: persona, in: model) {
            // Edit mode: the drafts *are* the set now — name, labels, and
            // quick labels replaced wholesale.
            set = existing
            if let index = model.tagSets.firstIndex(where: { $0.id == existing.id }) {
                model.tagSets[index].name = name
                model.tagSets[index].tags = tags
            }
            model.quickLabels[set.id.uuidString] = quickTags
        } else if let existing = model.tagSets.first(where: {
            $0.name.lowercased() == name.lowercased()
        }) {
            // A pre-existing set of the same name — counts as added; merge
            // in the quick labels without disturbing what it already has.
            set = existing
            let present = model.quickLabels(for: set)
            model.quickLabels[set.id.uuidString, default: []].append(
                contentsOf: quickTags.filter { tag in
                    !present.contains {
                        normalizeKey($0.key) == normalizeKey(tag.key)
                            && $0.value == tag.value
                    }
                })
        } else {
            set = TagSet(name: name, tags: tags, symbolName: persona.symbol)
            model.tagSets.append(set)
            model.quickLabels[set.id.uuidString] = quickTags
        }
        if !createdSets.contains(where: { $0.setID == set.id }) {
            createdSets.append(CreatedSet(setID: set.id, personaID: persona.id))
        }
        return set
    }
}

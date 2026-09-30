# Slice 04: Auto-Type editing in the Mac entry and group editors

> Parent: [`epic.md`](./epic.md) · Depends on: 02 (and 03 for inline sequence validation)

## Goal

Mac users can enable or disable Auto-Type per entry and per group, set custom sequences, and manage an entry's associations inside NextPass.

## Scope

**In:**

- **Entry editor** (`EntryEditView`, macOS only): an "Auto-Type" section. It uses the macOS grouped-form rules: `macGroupedForm`, `macFormFieldStyle`, `macLabelsHidden`. It contains:
  - An "Enable Auto-Type" toggle.
  - A choice between "Use group default" and "Custom sequence". A custom sequence gets a monospaced text field, prefilled with the currently inherited sequence when the user switches to custom.
  - An inline validation message from the slice 03 parser. Save is blocked while the sequence is invalid.
  - A small "Sequence reference" help popover listing the supported placeholders and modifiers, including that `#` means Command.
  - An "Associations" list. Each row has a pattern and an optional sequence. Rows can be added, edited, and deleted.
    - The pattern field is labelled for app names ("App name or pattern, e.g. `*Remote Desktop*`"). Existing KeePassXC window-title patterns are shown and kept verbatim, but a caption notes that NextPass matches them against app names.
    - An empty association sequence means "use the entry's sequence".
  - Obfuscation isn't shown and is preserved.
  - Everything goes through the slice 02 `EntryEdit` operation, so the draft, history, save, and conflict flows are unchanged.
- **Group editor** (`GroupEditView`, macOS only):
  - An "Auto-Type" tri-state picker: Inherit / On / Off.
  - An optional default sequence field with the same validation.
- **Scope of the UI.** The editing UI is gated behind `KEEFORGE_AUTO_TYPE` on macOS. iOS shows nothing new, and its editors preserve the values untouched (guaranteed by slice 02).
- **Entry detail view.** Shows "Auto-Type: Custom sequence" or "Disabled" as a secondary line when the value isn't the default, so users can see the state without opening the editor.

**Out:**

- Matching associations to running apps (slice 05).
- iOS editing.
- A sequence "recorder".

## Affected areas

- **Modified:**
  - `KeeForge/Views/Entry/EntryEditView.swift` and its view model
  - `KeeForge/Views/Groups/GroupEditView` (or the group editor's actual location) and `GroupEditViewModel`
  - `EntryDetailView.swift`
  - `KeeForge/Views/Entry/AGENTS.md`, `KeeForge/Views/README.md` (identifier surface)
- **New:** an Auto-Type editor section view and a sequence help view. Put them next to the entry editor, gated.

## KeeForge bits

- **Targets:** The view files are in `KeeForgeMac`. If they sit in a shared `Views/` folder picked up by iOS and the AutoFill allow-lists, gate them with `#if os(macOS) && KEEFORGE_AUTO_TYPE` and keep them out of both AutoFill allow-lists. Those lists must stay byte-identical.
- **project.yml:** No changes expected; if a new folder needs excluding, apply it identically to both AutoFill allow-lists and run `xcodegen generate`.
- **Accessibility identifiers:**
  - New:
    - `entry-edit.auto-type.enabled`
    - `entry-edit.auto-type.mode`
    - `entry-edit.auto-type.sequence`
    - `entry-edit.auto-type.sequence-error`
    - `entry-edit.auto-type.help`
    - `entry-edit.auto-type.association.<index>`
    - `entry-edit.auto-type.association.<index>.pattern`
    - `entry-edit.auto-type.association.<index>.sequence`
    - `entry-edit.auto-type.association-add`
    - `entry-edit.auto-type.association.<index>.delete`
    - `group-edit.auto-type.mode`
    - `group-edit.auto-type.sequence`
    - `entry-detail.auto-type-summary`
  - All existing `entry-edit.*` and `group-edit.*` identifiers are preserved.
  - The association list must follow the `ForEach` single-row-type rule in `KeeForge/Views/README.md`.

## Testing

- **Unit:** `EntryEditViewModelTests.swift` (Mac-guarded cases)
  - Toggling enabled produces the slice 02 edit.
  - Switching to custom prefills the inherited sequence.
  - An invalid sequence blocks save and exposes the error.
  - Associations can be added, reordered, and deleted, and those operations persist in order.
  - An untouched entry produces no Auto-Type edit, so no spurious history snapshot.
- **Unit:** `GroupEditViewModelTests.swift`
  - The Inherit / On / Off picker maps to `null` / `True` / `False`.
  - Clearing the sequence removes it.
  - An invalid sequence blocks save.
- Run the slice:

  ```
  -only-testing:KeeForgeMacTests/EntryEditViewModelTests -only-testing:KeeForgeMacTests/GroupEditViewModelTests
  ```

- **Integration / UI:**
  - Re-run `MacScreenshotAuditUITests` for the entry and group editors.
  - Optionally add one `MacSmokeUITests` case: add an association, save, and reopen shows it. Only if the view model seam leaves a gap.
- **Manual:**
  - Edit a sequence in NextPass, save, and open in KeePassXC. Its Auto-Type tab shows the same sequence and associations.
  - A group set to Off disables Auto-Type for a child entry (slice 03 behavior).
  - Check the layout in both light and dark mode at the narrowest editor width.
- **Edge cases that apply:** editing while the database locks (the existing editor lock behavior applies), cloud save conflicts (existing flow), history entries staying read-only.

## Exit criteria

- [ ] Unit tests above pass.
- [ ] Screenshot audit reviewed.
- [ ] Six-locale strings plus `LocalizationTests`, and `normalize-xcstrings` run.
- [ ] Identifier docs updated.
- [ ] No force unwraps.

## CHANGELOG entry

`- Mac: Edit Auto-Type sequences and app associations for entries and groups.`

# Slice 02: Model and round-trip KDBX Auto-Type data

> Parent: [`epic.md`](./epic.md) · Depends on: —

## Goal

Entry `<AutoType>` and group `<DefaultAutoTypeSequence>` / `<EnableAutoType>` become modeled, editable fields. They round-trip byte-faithfully wherever they're untouched and serialize correctly when edited.

## Scope

**In:**

- **Entry model.** An Auto-Type value on the entry with these fields:
  - enabled
  - data-transfer obfuscation (an integer, kept as-is)
  - an optional default sequence
  - an ordered list of associations, each a window pattern plus an optional sequence

  An entry with no `<AutoType>` element parses to "absent", and the serializer never invents one.
- **Group model.**
  - An optional `DefaultAutoTypeSequence` string.
  - `autoTypeEnabled: KPInheritableBool?`, mirroring `searchingEnabled` exactly: `nil` means no element; an unparseable value stays opaque XML.
- **Parser.**
  - Parse these in the same parser delegate that both KDBX 4 and KDBX 3.1 use.
  - Count them as known children only when they parse; otherwise they stay in `unknownXML`, as `EnableSearching` does.
  - Unknown children *inside* `<AutoType>` (future KeePass fields) must survive. Either keep the whole element opaque when it contains children we don't model, or carry the unknown inner children as opaque nodes with positions. Pick the one that matches the existing opaque-node machinery with the least new surface, and document the choice in `KeeForge/Models/AGENTS.md`.
- **Serializer.**
  - Emit in KeePass order. For groups: `DefaultAutoTypeSequence`, then `EnableAutoType`, immediately before `EnableSearching`. For entries: `<AutoType>` after `<String>`/`<Binary>` and before `<History>`, matching KeePass/KeePassXC writer order.
  - Opaque siblings keep their positions via `insertionIndex`.
  - Associations stay in their original order.
  - Empty elements are written as they were read (`<DefaultSequence/>` vs. omitted).
- **History.** History entries carry their own Auto-Type values and round-trip them.
- **Edits.**
  - `EntryEdit` gains operations that set an entry's Auto-Type value and set a group's default sequence / Auto-Type enabled flag, with Codable payloads mirroring `InheritableBoolPayload`.
  - `DatabaseDraft` applies them and removes any preserved opaque copy (`removeDirectChildren(named:)`) so nothing is written twice.
  - Editing an entry snapshots its previous Auto-Type into history like any other field.
- **Resolution helpers.**
  - Group-tree resolution of "Auto-Type effectively enabled": this entry is enabled and the nearest explicit group value wins (KeePass semantics). Follow the `autoFillEntries` pattern.
  - An "effective default sequence": entry, then group chain to the root, then `nil` meaning "use the built-in default". These are pure model functions; slice 03 consumes them.

**Out:**

- Sequence parsing and validation (slice 03).
- Editing UI (slice 04).
- Any change to what slice 01 types.

## Affected areas

- **Modified (stable core):** `Entry.swift`, `Group.swift`, `KDBXParser.swift`, `KDBXXMLSerializer.swift`, `EntryEdit.swift`, `DatabaseDraft.swift`.
- **Possibly modified:** `OpaqueXMLNodes.swift`, only if inner-child preservation needs it.
- **Tests and fixtures:** `TestFixtures/generators/kitchen_sink.py`, if a fixture needs multiple associations, a disabled group, or a nested default sequence. Regenerate per `TestFixtures/README.md`.
- **Docs:** `KeeForge/Models/AGENTS.md`, `TestFixtures/README.md`.

## KeeForge bits

- **Targets:** Model files keep their current membership: every target, including both AutoFill extensions. They must stay extension-safe, with no AppKit.
- **project.yml:** No changes.
- **Accessibility identifiers:** N/A (no views).

## Testing

- **Unit:** `KDBXRoundTripTests.swift`
  - The `Round Trip` fixture's entry `<AutoType>` (`DefaultSequence` plus `RoundTrip Login` association) parses into the model and re-serializes to identical XML.
  - Multiple associations keep their order.
  - An association without `KeystrokeSequence` survives.
  - `<AutoType>` with an unknown inner child survives unchanged.
  - Group `DefaultAutoTypeSequence` + `EnableAutoType` values `null`, `True`, and `False` each round-trip, next to `EnableSearching` in the correct order.
  - An unparseable `EnableAutoType` stays opaque and unchanged.
  - A group with neither element serializes neither.
  - History entries keep their own Auto-Type.
  - KDBX 3.1 fixtures parse the same fields.
- **Unit:** `DatabaseDraftTests.swift`
  - Setting an entry's Auto-Type writes one `<AutoType>` and drops the preserved opaque copy.
  - Setting a group's enable flag to inherit writes `null`.
  - Clearing a group default sequence removes the element.
  - An entry edit snapshots the old Auto-Type into history.
- **Unit:** `ModelLogicTests.swift`
  - Effective enabled: the nearest explicit group value wins (KeePass semantics); inherit all the way up means enabled.
  - Effective default sequence: entry wins; the nearest group wins over the root; `nil` when nothing is set.
- **Compatibility:** `KDBXCompatibilityTests.swift` cases for edited Auto-Type re-read by the pykeepass/KeePassXC artifacts, plus `KDBX_COMPAT_SCHEME=KeeForgeMac ci_scripts/run_kdbx_compatibility_gate.sh` and the iOS gate.
- Run the slice:

  ```
  -only-testing:KeeForgeTests/KDBXRoundTripTests -only-testing:KeeForgeTests/DatabaseDraftTests -only-testing:KeeForgeTests/ModelLogicTests -only-testing:KeeForgeTests/KDBXCompatibilityTests
  ```

- **Integration / UI:** N/A (no UI).
- **Manual:**
  - Open a KeePassXC database with custom sequences in NextPass, edit an unrelated entry, save, and reopen in KeePassXC. Sequences and associations are intact.
- **Edge cases that apply:** very long sequences, associations with regex `//…//` patterns stored verbatim, XML-escaped characters in sequences (`<`, `&`, `{`), an empty `<AutoType/>`.

## Exit criteria

- [ ] Unit and compatibility tests above pass on iOS and Mac.
- [ ] Both local KDBX compatibility gates pass.
- [ ] `KeeForge/Models/AGENTS.md` records the new modeled elements and the inner-child choice.
- [ ] No force unwraps; models stay extension-safe.

## CHANGELOG entry

`N/A — Auto-Type data was already preserved; the user-visible entries land with slices 03 and 04.`

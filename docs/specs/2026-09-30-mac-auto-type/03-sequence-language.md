# Slice 03: Sequence language and effective-sequence resolution

> Parent: [`epic.md`](./epic.md) · Depends on: 01, 02

## Goal

Perform Auto-Type types each entry's *effective* sequence (entry, then group chain, then built-in default) using KeePassXC's sequence grammar, and respects disabled entries and groups.

## Scope

**In:**

- **Sequence parser.** A pure parser from a sequence string to a validated list of tokens, or a structured error naming the offending token and its position. Supported grammar, KeePassXC-compatible:
  - Field placeholders: `{USERNAME}`, `{PASSWORD}`, `{TITLE}`, `{URL}`, `{NOTES}`, `{TOTP}`, `{S:<custom field name>}`. `{REF:…}` inside field values resolves as in copy.
  - Keys: `{TAB}`, `{ENTER}`, `{SPACE}`, `{BS}`/`{BACKSPACE}`, `{DEL}`/`{DELETE}`, `{INS}`/`{INSERT}`, `{ESC}`, `{UP}`, `{DOWN}`, `{LEFT}`, `{RIGHT}`, `{HOME}`, `{END}`, `{PGUP}`, `{PGDN}`, `{F1}`–`{F16}`.
  - Repeats: `{TAB 3}`, `{ENTER 2}` and so on, capped at 100.
  - Delays: `{DELAY n}` pauses n ms (cap 10 s); `{DELAY=n}` sets the between-key delay for the rest of the sequence (cap 500 ms).
  - Modifiers applied to the next key or character: `+` Shift, `^` Control, `%` Option, `#` Command. On macOS, `#` is Command; document the mapping in the Settings help text from slice 04.
  - Literal escapes: `{+}`, `{^}`, `{%}`, `{~}`, `{#}`, `{(}`, `{)}`, `{[}`, `{]}`, `{{}`, `{}}`.
  - `{CLEARFIELD}`: select-all then delete, as ⌘A followed by Backspace. KeePassXC's Control-based variant doesn't work on macOS.
  - Plain characters are typed literally.
  - Placeholder names are matched case-insensitively.
  - Unknown placeholders or unsupported ones listed in the epic's Out of scope are parse errors. Auto-Type reports the error and types nothing; it never partially types.
- **Plan building.** The slice 01 plan now comes from the parsed effective sequence:
  - Field values containing newlines type Enter.
  - Field values containing tabs type Tab.
  - `{TOTP}` is computed while the plan is built.
  - The Touch ID gate applies when the plan includes the password or any protected custom field.
- **Modifier combos.** A modifier with a letter (`^a`, `#v`) needs a keycode. Resolve it through the *current* keyboard layout (`TISCopyCurrentKeyboardLayoutInputSource` + `UCKeyTranslate` reverse lookup) so `#z` on a German QWERTZ layout presses the physical key that produces `z`. Unmodified text keeps using Unicode strings.
- **Effective sequence.** Resolved from slice 02's helpers:
  1. entry `DefaultSequence`
  2. nearest group `DefaultAutoTypeSequence` up to the root
  3. the built-in default, which shrinks when username or password is empty

  Associations are not used here (they drive slice 05).
- **Enabled flag.** When Auto-Type is effectively disabled for the entry (entry disabled, or the nearest explicit group value is disabled — KeePass semantics), the Perform Auto-Type action is disabled and its help text explains why.

**Out:**

- Editing sequences (slice 04).
- Matching associations to apps (slice 05).
- `{PICKCHARS}`, `{T-CONV}`, `{T-REPLACE-RX}`, `{APPACTIVATE}`, `{BEEP}`, `{VKEY}`, `{C:…}`, and `{MODE=VIRTUAL}` (epic Out of scope).

## Affected areas

- **New:**
  - The sequence parser and token types: platform-neutral, but compiled only into gated Mac targets, since nothing else uses them.
  - The layout-aware keycode lookup (Mac only).
- **Modified:**
  - Auto-Type plan builder and coordinator (slice 01)
  - Perform Auto-Type enablement in menu, context menu, and detail view
  - `KeeForge/Services/<AutoType>/AGENTS.md`

## KeeForge bits

- **Targets:** `KeeForgeMac` and `KeeForgeMacTests`, gated by `KEEFORGE_AUTO_TYPE`.
- **project.yml:** No changes.
- **Accessibility identifiers:** No new ones; `entry-detail.auto-type` and `entry-row.auto-type-context` are preserved (now sometimes disabled).

## Testing

- **Unit:** `AutoTypeSequenceParserTests.swift`
  - Every supported placeholder and key parses.
  - Parsing is case-insensitive.
  - Repeats parse, and 101 is rejected.
  - `{DELAY 500}` and `{DELAY=50}` parse, and values over the caps are rejected.
  - Modifier prefixes apply to exactly the next token, and stacked modifiers like `^+a` work.
  - All literal escapes parse.
  - Unbalanced braces, unknown placeholders, and unsupported placeholders like `{PICKCHARS}` each produce an error with the right position.
  - `{S:My Field}` keeps spaces and case in the field name.
- **Unit:** `AutoTypePlanTests.swift` (extended)
  - The entry sequence overrides the group sequence.
  - The nearest group overrides the root.
  - With no sequence anywhere, the shrinking default applies.
  - A value with a newline produces an Enter step.
  - `{TOTP}` produces the current code.
  - `{S:missing}` is an error, and nothing is typed.
  - A plan with only `{USERNAME}` doesn't require auth; a plan with `{S:<protected field>}` does.
  - `{CLEARFIELD}` produces ⌘A then Backspace.
- **Unit:** `AutoTypeKeyboardLayoutTests.swift` (Mac): the US layout maps `a` → `kVK_ANSI_A`. Testing `z` on German requires switching the input source, which is flaky; cover it manually unless layout data can be injected.
- **Unit:** `AutoTypeCoordinatorTests.swift` (extended)
  - An effectively disabled entry reports disabled and posts nothing.
  - A parse error posts nothing.
- Run the slice:

  ```
  -only-testing:KeeForgeMacTests/AutoTypeSequenceParserTests -only-testing:KeeForgeMacTests/AutoTypePlanTests -only-testing:KeeForgeMacTests/AutoTypeCoordinatorTests
  ```

- **Integration / UI:** N/A (synthetic input; see slice 01).
- **Manual:**
  - A KeePassXC-authored database with `{USERNAME}{TAB 2}{PASSWORD}{DELAY 1000}{ENTER}` types as expected into a slow login dialog.
  - `#a` selects all in TextEdit on a German layout.
  - A group with Auto-Type disabled greys out the action for its entries.
- **Edge cases that apply:** a sequence that is only a delay, sequences typing into NextPass (still blocked), lock during `{DELAY}` (a hard lock cancels), very long sequences.

## Exit criteria

- [ ] Unit tests above pass.
- [ ] Manual checks done.
- [ ] Six-locale error strings plus `LocalizationTests`.
- [ ] No force unwraps; plan building off main.

## CHANGELOG entry

`- Mac: Auto-Type now follows custom Auto-Type sequences and disabled groups from your database, including delays, special keys, and one-time codes.`

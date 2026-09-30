# Epic: Mac Auto-Type

## Summary

Add KeePass-style Auto-Type to the macOS app. NextPass types an entry's credentials into another app as synthetic keystrokes. This covers apps where paste and AutoFill don't work: remote desktops, VMs, games, Java/Electron login dialogs, and fields that block paste. The model is KeePassXC's macOS implementation, adapted to our sandboxed builds.

## Clarified requirements

- **Q:** How much should the first shipped version cover?
  **A:** Layered. Slice 1 is an "Auto-Type" action on an entry (plus a menu shortcut) that hides NextPass and types the default sequence into the previous app. Later slices add custom sequences, the global hotkey, and matching plus a picker.
- **Q:** Should NextPass read and edit Auto-Type settings (sequences, window associations, enable flags) in the database?
  **A:** Read and edit. Parse `<AutoType>` into the model and add an Auto-Type section to the Mac entry editor. This touches stable-core parser, writer, and `Entry` files, with round-trip tests.
- **Q:** How should the global hotkey find the entry?
  **A:** By app name only. Match against the frontmost app's name or bundle ID. There is no Screen Recording prompt, which means coarser matches than KeePassXC's window-title matching.
- **Q:** Which builds must ship Auto-Type?
  **A:** Both, gated. Build it for the App Store and direct-download builds, with a compile-time switch so it can ship in the direct download only if App Review rejects it.

## Research

- **Posting keystrokes works in the sandbox.** It uses the separate "post event" TCC privilege, not full Accessibility. Check it with `CGPreflightPostEventAccess` and request it with `CGRequestPostEventAccess`. The AX API stays unavailable to sandboxed apps. Source: Quinn (Apple DTS), [forum thread 789896](https://developer.apple.com/forums/thread/789896).
- **Global hotkeys need no permission.** Carbon `RegisterEventHotKey` works in the sandbox. [sindresorhus/KeyboardShortcuts](https://github.com/sindresorhus/KeyboardShortcuts) wraps it and is App Store compatible. Option/Shift-only hotkeys were rejected on macOS 15.0 and allowed again on 15.2 ([forum thread 763878](https://developer.apple.com/forums/thread/763878)).
- **Window titles need Screen Recording.** Since 10.15, `kCGWindowName` comes back empty without it. We skip window titles and match on the app name only, per the answer above.
- **How KeePassXC types** (`src/autotype/mac/AutoTypeMac.cpp`):
  - Text is sent as one Unicode string per keyboard event (`CGEventKeyboardSetUnicodeString`), so it does not depend on the keyboard layout. Special keys use fixed `kVK_*` keycodes.
  - Timing: 25 ms between keys and a 500 ms start delay.
  - It stops if the frontmost PID changes partway through.
  - For "Perform Auto-Type" on an entry, it activates the previously active app, then hides itself.
- **Sequence grammar and default resolution** (KeePassXC `AutoType::parseSequence`, `Group::effectiveAutoTypeSequence`):
  - The default sequence comes from the entry's `DefaultSequence`, then the group chain up to the root, then `{USERNAME}{TAB}{PASSWORD}{ENTER}`.
  - `EnableAutoType` resolves like `EnableSearching`: the nearest explicit group value wins (KeePass semantics), so a disabled group turns Auto-Type off below it unless a nearer group turns it back on.
  - KDBX has no database-level default; the root group's `DefaultAutoTypeSequence` plays that role.
- **KDBX schema.**
  - Entry: `<AutoType><Enabled/><DataTransferObfuscation/><DefaultSequence/><Association><Window/><KeystrokeSequence/></Association>*</AutoType>`
  - Group: `<DefaultAutoTypeSequence/>` and `<EnableAutoType>` (`null` means inherit, otherwise `True`/`False`).
  - KeePassXC stores `DataTransferObfuscation` but doesn't implement it.
- **Secure Input.** When another app holds Secure Event Input (Terminal's Secure Keyboard Entry, some password fields), synthetic keystrokes may be dropped. Detect it with `IsSecureEventInputEnabled()`. KeePassXC doesn't check for it; we do and tell the user.
- **App Store precedent.** Sandboxed text expanders ship on the Mac App Store (for example Rocket Typist). App Review is reportedly inconsistent, which is why the compile-time gate exists.

## Stable Core Impact

Slice 02 touches `KDBXParser.swift`, `KDBXXMLSerializer.swift`, `Entry.swift`, `Group.swift`, `EntryEdit.swift`, and `DatabaseDraft.swift`. It promotes entry `<AutoType>` and group `<DefaultAutoTypeSequence>` / `<EnableAutoType>` from opaque XML to modeled fields, following the `EnableSearching` precedent (`KPInheritableBool`, `searchingEnabled`).

This is intentional format work. Tests added:

- Round-trip and ordering cases in `KDBXRoundTripTests`.
- The compatibility matrix in `KDBXCompatibilityTests`.
- Draft/edit cases in `DatabaseDraftTests`.

The Mac KDBX compatibility gate also has to pass. No other slice touches stable core.

## Slice plan

| # | Slice | File | Depends on |
|---|-------|------|------------|
| 01 | Perform Auto-Type from an entry (default sequence) | `01-perform-auto-type.md` | — |
| 02 | Model and round-trip KDBX Auto-Type data | `02-kdbx-auto-type-model.md` | — |
| 03 | Sequence language and effective-sequence resolution | `03-sequence-language.md` | 01, 02 |
| 04 | Auto-Type editing in the Mac entry and group editors | `04-auto-type-editing.md` | 02 (03 for sequence validation) |
| 05 | Global hotkey, app matching, and picker | `05-global-hotkey-and-picker.md` | 03 |

Why this split:

- **Slice 01** is the smallest thing that works end to end: permission, handing focus back, typing, the lock and Touch ID gates, and the build gate. It ships real value on its own; the reporter's "apps where paste doesn't work" case is covered by it alone.
- **Slice 02** is pure format work in stable core. It can land in parallel with 01 and is reviewed against the compatibility gate, separate from UI work.
- **Slice 03** joins them: stored sequences start driving what gets typed.
- **Slices 04 and 05** are independent UI layers on top of 03. Slice 04 could land before 05 or after it.

Merging 02 into 03 would mix a stable-core format review with a keystroke-engine review. Splitting 05 further (hotkey vs. picker) would give us a hotkey with nothing useful to do.

## Cross-slice notes

- **Build gate:**
  - All Auto-Type code sits behind a Swift compilation condition, `KEEFORGE_AUTO_TYPE`, set for `KeeForgeMac` and `KeeForgeMacTests` in both `project.yml` and `project-direct.yml`.
  - If App Review rejects it, ship it in the direct download only by removing `KEEFORGE_AUTO_TYPE` from both `KeeForgeMac` and `KeeForgeMacTests` in `project.yml`; `project-direct.yml` keeps it.
  - The model and serializer work in slice 02 is **not** gated: it is platform-neutral format support and preserves data on iOS too.
- **Platform:** Mac only. iOS gets the slice 02 model (for round-trip fidelity) but no Auto-Type UI or engine.
- **Permissions and entitlements:**
  - The only runtime permission is the post-event privilege (it appears under Privacy & Security → Accessibility). There is no Screen Recording and no AX API.
  - No new entitlements or Info.plist keys; slice 01 confirms this on a sandboxed Developer ID build.
  - `docs/macos-security-notes.md` gains an Auto-Type section: permission, secure-input caveat, keystrokes being observable by the target app and by any input monitors.
- **Network:** None.
- **Secrets and lock state:**
  - The full keystroke plan (username, password, TOTP, custom fields) is resolved while the database is unlocked, **before** NextPass hands off focus. That way the `appDeactivates` lock policy can lock the database mid-type without breaking typing and without being suppressed.
  - The resolved plan holds plaintext only for the duration of typing, lives only in the typing task, and is discarded when typing finishes, fails, or is cancelled.
  - Secret values are read through `EncryptedValue` / `DatabaseViewModel.resolvedPassword(for:)`, never cached elsewhere.
  - `{TOTP}` is computed when the plan is built.
- **Touch ID:** When the sequence types the password or a protected field, Auto-Type goes through the same gate as copying a password (`SettingsService.requireAuthenticationToCopyPasswords` + `BiometricService`). Sequences without secrets skip the gate.
- **Threading:**
  - Plan resolution happens off main.
  - Event posting runs on a dedicated serial task with async delays; it never blocks the main thread.
  - AppKit activation calls stay on main.
- **Typing defaults** (KeePassXC parity): 500 ms start delay, 25 ms between keys, abort if the frontmost app changes partway through. Delays aren't user-configurable in this epic; the `{DELAY}` / `{DELAY=}` placeholders from slice 03 cover per-entry needs.
- **Never type into NextPass itself.** If the target app is NextPass (or none can be determined), do nothing and show an error.
- **Localization:** Every new string ships in `en`, `de`, `fr`, `es`, `zh-Hans`, `zh-Hant`, and `ja`. Run `normalize-xcstrings` and `LocalizationTests`.
- **CHANGELOG:** Slices 01, 03, 04, and 05 each add their own line under `## Unreleased`. Slice 02 has no user-visible effect of its own (Auto-Type data was already preserved), so it adds no line.

## Out of scope

- Window-title matching and Screen Recording permission.
- iOS/iPadOS Auto-Type (no system mechanism exists) and the AutoFill extension.
- KeePass two-channel obfuscation (`DataTransferObfuscation=1`). It is stored and round-tripped but ignored when typing, as in KeePassXC.
- `{PICKCHARS}`, `{T-CONV}`, `{T-REPLACE-RX}`, `{APPACTIVATE}`, `{BEEP}`, `{VKEY}`, `{C:…}`, and `{MODE=VIRTUAL}`.
- User-configurable start and key delays.
- The global "re-type last match for 15 s" shortcut.
- Browser-extension integration.

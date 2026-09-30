# Slice 05: Global hotkey, app matching, and picker

> Parent: [`epic.md`](./epic.md) · Depends on: 03

## Goal

From any app, a user-configured global hotkey finds the entries whose Auto-Type matches the frontmost app and types the chosen one into it, without switching to NextPass first.

## Scope

**In:**

- **Hotkey.**
  - A global Auto-Type hotkey registered with Carbon via [sindresorhus/KeyboardShortcuts](https://github.com/sindresorhus/KeyboardShortcuts). It is sandbox-safe, well maintained, and ships a SwiftUI recorder. Add it as an SPM package linked only into `KeeForgeMac`.
  - No hotkey is set by default; the user records one in Settings.
  - Registered only while NextPass is running. Launch-at-login is out of scope.
- **Settings** (`MacSecuritySettingsTab`, or a new "Auto-Type" settings tab if the security pane gets crowded; the implementer decides from the screenshot audit):
  - the hotkey recorder
  - an "Always ask before typing" toggle (default **on**, matching KeePassXC)
  - the slice 01 permission status
- **Capturing the target.** When the hotkey fires, capture the frontmost app (name, bundle ID, PID) *before* NextPass activates anything. That app is the target.
- **Matching.** Across every unlocked database in the session, collect entries where Auto-Type is effectively enabled (slice 02/03) and at least one of these holds:
  - An association's pattern matches the target app's localized name or bundle ID. `*` is a wildcard over the full string, case-insensitive; `//regex//` patterns are case-insensitive regexes. The association's sequence (or the entry's effective one if empty) is the sequence to type.
  - The entry title case-insensitively equals the app name, or contains it as a whole word. The entry's effective sequence is used.
  - The entry URL's host contains the bundle ID's last component, or the app name as a whole word. This is a weak signal, but KeePassXC also matches on URL.

  Rules:

  - Expired entries are excluded.
  - Entries in the recycle bin are excluded.
  - An entry that matches through several associations yields one row per distinct sequence.
- **Picker.** A floating, non-activating-feeling `NSPanel` hosting SwiftUI:
  - A search field, then the matches, then "all entries" when searched.
  - Keyboard driven: arrows, Return to type, Esc to cancel. Follow the Mac keyboard-navigation guidance in the root `AGENTS.md`; this is one of the known AppKit escape-hatch cases if SwiftUI can't do it.
  - Shows entry title, username, database name, and which rule matched.
  - Choosing a row closes the panel, re-activates the captured target, and runs the slice 01/03 coordinator with that entry and sequence.
  - The panel is shown when "Always ask" is on, when there are zero matches (so the user can search), or when there is more than one match.
  - With exactly one match and "Always ask" off, typing starts immediately. The Touch ID gate still applies.
- **Locked database.** If no database is unlocked when the hotkey fires:
  1. Bring NextPass forward to its unlock UI.
  2. After a successful unlock, open the picker for the originally captured target.
  3. If the user cancels the unlock, drop the request.
- **Never target NextPass.** A hotkey press while NextPass is frontmost does nothing, and can beep.

**Out:**

- Window-title matching and Screen Recording (epic).
- Re-type-last shortcut.
- Launch at login.
- Per-database hotkeys.

## Affected areas

- **New:**
  - The hotkey service (wrapping KeyboardShortcuts)
  - The pure app-matcher
  - The picker panel and view model
  - Auto-Type settings UI
- **Modified:**
  - `project.yml` and `project-direct.yml` (the package)
  - `KeeForgeApp.swift` (hotkey registration and lifecycle)
  - Unlock flow hook for the resume-after-unlock step
  - `SettingsService`: the "always ask" key and the hotkey storage key, if KeyboardShortcuts' own `UserDefaults` storage isn't used directly. Prefer the library's storage.
  - `docs/macos-security-notes.md`: the hotkey, and the fact that the picker exposes entry titles over other apps
  - The Auto-Type services `AGENTS.md`
  - The root `AGENTS.md` macOS notes, if the picker becomes a new AppKit escape hatch

## KeeForge bits

- **Targets:**
  - The KeyboardShortcuts package, hotkey service, picker, and settings UI: `KeeForgeMac` only.
  - The pure matcher is compiled into `KeeForgeMac` and `KeeForgeMacTests`.
  - All of it is gated by `KEEFORGE_AUTO_TYPE`.
  - Nothing is added to the AutoFill allow-lists.
- **project.yml:** Add the `KeyboardShortcuts` package (pinned `from:` a current release) and link it to `KeeForgeMac` in both `project.yml` and `project-direct.yml`, then run `xcodegen generate`.
- **Accessibility identifiers:**
  - `settings.auto-type.hotkey`
  - `settings.auto-type.always-ask`
  - `auto-type-picker.search`
  - `auto-type-picker.row.<index>`
  - `auto-type-picker.match-reason.<index>`
  - `auto-type-picker.cancel`
  - Slice 01 settings identifiers are preserved.

## Testing

- **Unit:** `AutoTypeMatcherTests.swift`
  - A wildcard association matches the app name, and matches the bundle ID.
  - `//regex//` matches, and an invalid regex never matches and never crashes.
  - Matching is case-insensitive.
  - Title "Slack" matches app "Slack", and title "Slack work" matches too; title "Sla" does not match app "Slack".
  - URL host matching.
  - Disabled entries or groups, expired entries, and recycle-bin entries are excluded.
  - Two associations with different sequences give two rows.
  - An empty association sequence falls back to the effective sequence.
  - KeePassXC window-title patterns like `*Mozilla Firefox*` match the app name "Firefox" only when the pattern allows it (documents the coarser behavior).
- **Unit:** `AutoTypePickerViewModelTests.swift`
  - Search filters across databases.
  - Always-ask on with one match shows the picker.
  - Always-ask off with one match types directly.
  - Zero matches opens the picker with empty results.
  - Hotkey while locked queues the request and resumes after unlock; a cancelled unlock drops it.
  - Hotkey with NextPass frontmost does nothing.
- Run the slice:

  ```
  -only-testing:KeeForgeMacTests/AutoTypeMatcherTests -only-testing:KeeForgeMacTests/AutoTypePickerViewModelTests
  ```

- **Integration / UI:** Re-run `MacScreenshotAuditUITests` for the settings tab and picker. The global hotkey itself is manual only.
- **Manual:**
  - Record ⌃⌥A, focus a Remote Desktop session, and press it. The picker shows the associated entry, and Return types into the remote session.
  - Hotkey while locked: unlock, then the picker appears for the original app.
  - Hotkey still works after the Mac sleeps and wakes.
  - Test a sandboxed App Store-config build and a direct build.
- **Edge cases that apply:** hotkey conflicts with the system or other apps (the recorder warns), the target app quitting while the picker is open (abort with a notice), multiple unlocked databases, `appDeactivates` lock firing when NextPass deactivates after the picker (the plan is already resolved; see the epic).

## Exit criteria

- [ ] Unit tests above pass.
- [ ] Manual checks done on both build configs.
- [ ] Screenshot audit reviewed.
- [ ] Six-locale strings plus `LocalizationTests`.
- [ ] Security notes updated.
- [ ] `xcodegen generate` run for both specs.

## CHANGELOG entry

`- Mac: Global Auto-Type hotkey that finds matching entries for the app you're in and types the one you pick.`

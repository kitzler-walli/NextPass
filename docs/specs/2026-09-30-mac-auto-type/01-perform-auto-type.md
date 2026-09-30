# Slice 01: Perform Auto-Type from an entry

> Parent: [`epic.md`](./epic.md) · Depends on: —

## Goal

On macOS, a selected entry can be typed as `{USERNAME}{TAB}{PASSWORD}{ENTER}` into the app that was active before NextPass. This is the whole Auto-Type pipeline end to end, driving a fixed default sequence.

## Scope

**In:**

- **Entry points.** A "Perform Auto-Type" action in three places:
  - The Mac `Entry` menu (`KeeForgeCommands`), with shortcut ⇧⌘V.
  - The entry row context menu.
  - The Mac entry detail view.

  Disabled when no entry is selected or the database is locked.
- **Default sequence.** A fixed sequence of `{USERNAME}{TAB}{PASSWORD}{ENTER}`. Like KeePassXC, it shrinks to `{PASSWORD}{ENTER}` when the username is empty and to `{USERNAME}{ENTER}` when the password is empty. `{REF:}` references in username and password are resolved exactly as copying does.
- **Typing plan.** A plan type: an ordered list of steps (literal text, a named key, a delay). It is built while unlocked, before focus moves (see the epic's secrets note).
  - Building the plan takes the Touch ID gate when the plan includes the password, the same gate `EntryRowCopyActions.copyPassword` uses.
  - If authentication fails or is cancelled, nothing is typed.
- **Tracking the target app.** A Mac-only service watches `NSWorkspace` activation notifications and keeps the last active app that isn't NextPass.
- **Handing off focus.** When the action is invoked:
  1. Hide NextPass and activate the target app using the macOS 14+ cooperative activation API (yield activation to the target), not the deprecated `activateIgnoringOtherApps`.
  2. Wait for the start delay (500 ms).
  3. Confirm the frontmost app is the target, then type.
  4. If it isn't the target, abort and show a notice.
- **Event posting.** A small protocol-backed service with a real `CGEvent` implementation and a test fake.
  - Text is sent as Unicode strings per event, independent of the keyboard layout.
  - Named keys (`TAB`, `ENTER`) use virtual keycodes.
  - 25 ms between keys.
  - Before each step, check that the frontmost app is still the target; abort otherwise.
- **Permission.**
  - Before handing off focus, check `CGPreflightPostEventAccess`.
  - If access is missing, stay in NextPass and show an explanation sheet with a button that calls `CGRequestPostEventAccess` and another that opens System Settings → Privacy & Security → Accessibility.
  - Never post events without access.
- **Secure Input.** After the start delay, if `IsSecureEventInputEnabled()` is true, don't type. Post a user notification or bring NextPass back with an alert saying another app has Secure Keyboard Entry turned on. Pick whichever the implementer finds more reliable; alerts from a hidden app are easy to miss.
- **Lock interplay.**
  - Under the `appDeactivates` lock policy, the database locks as NextPass hides. That is correct and must not be suppressed: the plan is already resolved.
  - Typing that is still running when lock happens finishes from the resolved plan.
  - A lock triggered by screen lock or sleep cancels typing immediately (`MacLockMonitor` → cancel).
- **Settings.** A read-only "Auto-Type" row in `MacSecuritySettingsTab` shows the permission status, with the same grant/open-settings buttons.
- **Build gate.** Add the `KEEFORGE_AUTO_TYPE` compilation condition to `KeeForgeMac` and `KeeForgeMacTests` in both project specs, and wrap all of the above in it.

**Out:**

- Stored sequences, associations, and enable flags (slices 02/03).
- Any sequence grammar beyond the fixed default (slice 03).
- The global hotkey and picker (slice 05).

## Affected areas

- **New** (Mac-only, gated):
  - An Auto-Type services folder under `KeeForge/Services/` holding:
    - the plan type
    - the event poster (protocol, `CGEvent` implementation, fake)
    - the target-app tracker
    - the permission check
    - a coordinator that runs gate → plan → hand-off → type
  - The permission explanation view.
- **Modified:**
  - `KeeForgeCommands.swift` (Entry menu item)
  - Mac entry row context menu and `EntryDetailView` (action)
  - `SettingsView.swift` (`MacSecuritySettingsTab` row)
  - `MacLockMonitor` wiring (cancel on hard lock)
  - `project.yml`, `project-direct.yml`
  - `docs/macos-security-notes.md`
  - `KeeForge/Services/README.md` and the new folder's `AGENTS.md` + `CLAUDE.md` symlink

## KeeForge bits

- **Targets:**
  - New services and the view: `KeeForgeMac` only (exclude from iOS via the `#if os(macOS) && KEEFORGE_AUTO_TYPE` guard, plus a `project.yml` exclude if the folder glob would otherwise pull it into iOS/AutoFill).
  - Not in either AutoFill allow-list.
  - Tests compile into `KeeForgeMacTests`.
- **project.yml:**
  - Add `KEEFORGE_AUTO_TYPE` to `SWIFT_ACTIVE_COMPILATION_CONDITIONS` for `KeeForgeMac` and `KeeForgeMacTests` (both specs).
  - Exclude the new services folder from iOS and AutoFill targets if needed.
  - Run `xcodegen generate` (and `xcodegen generate --spec project-direct.yml` to verify the direct spec, then restore).
- **Accessibility identifiers:** new `entry-detail.auto-type`, `entry-row.auto-type-context`, `settings.auto-type.permission-status`, `settings.auto-type.grant`, `auto-type-permission.grant`, `auto-type-permission.open-settings`. Existing identifiers are preserved.

## Testing

- **Unit:** `AutoTypePlanTests.swift`
  - Default plan for a full entry: username text, Tab, password text, Enter.
  - Username empty: password, Enter.
  - Password empty: username, Enter.
  - Both empty: an empty plan, and the action reports "nothing to type".
  - `{REF:}` in the password resolves to the referenced value.
  - Passwords with non-ASCII, emoji, and characters that need composing (é, ß, 中文) produce text steps with exactly those characters.
- **Unit:** `AutoTypeCoordinatorTests.swift` (fake poster, fake workspace, fake auth; guarded `#if os(macOS) && KEEFORGE_AUTO_TYPE`)
  - Permission missing: nothing is posted and the permission state is surfaced.
  - The target becomes frontmost after the delay: all steps are posted in order.
  - The frontmost app changes partway through: posting stops and the abort is reported.
  - Secure Input is enabled: nothing is posted.
  - Password copy authentication is required and denied: nothing is posted and focus is not handed off.
  - Password copy authentication is off: no auth prompt.
  - No previous app, or the previous app is NextPass: an error, nothing posted.
  - A hard lock during typing cancels posting.
  - An `appDeactivates` lock during typing does not cancel.
- Run the slice:

  ```
  -only-testing:KeeForgeMacTests/AutoTypePlanTests -only-testing:KeeForgeMacTests/AutoTypeCoordinatorTests
  ```

- **Integration / UI:** N/A. Synthetic input into another app can't run in CI (the Mac UI tests don't run there). Re-run `MacScreenshotAuditUITests` for the new settings row and detail action.
- **Manual** (sandboxed Developer ID build, and an App Store-config build):
  - First use prompts for permission; after granting, typing into TextEdit works.
  - Typing works into a Microsoft Remote Desktop / VM login, the motivating case.
  - With a German keyboard layout, a password containing `y`, `z`, `@`, `ü` arrives intact.
  - With Terminal → Secure Keyboard Entry on, the Secure Input notice appears and nothing is typed.
- **Edge cases that apply:** locked database (action disabled), lock mid-typing (both policies), NextPass as the only running app, entry with only a TOTP (nothing typed until slice 03), the user switching apps during the start delay.

## Exit criteria

- [ ] Unit tests above pass on `KeeForgeMac`.
- [ ] Both project specs build, the App Store config and the direct config.
- [ ] Manual checks done on a sandboxed build; confirm no entitlement change was needed and record that in `docs/macos-security-notes.md`.
- [ ] Six-locale strings plus `LocalizationTests`.
- [ ] No force unwraps; secrets via `EncryptedValue`; plan resolution off main.
- [ ] `xcodegen generate` run.

## CHANGELOG entry

`- Mac: Auto-Type an entry's username and password into the previous app with ⇧⌘V, for apps where paste and AutoFill don't work.`

# Auto-Type

macOS only, and only when `KEEFORGE_AUTO_TYPE` is set (`KeeForgeMac` and `KeeForgeMacTests` in both `project.yml` and `project-direct.yml`). Every file is wrapped in `#if os(macOS) && KEEFORGE_AUTO_TYPE`, the folder is excluded from the iOS app target, and it is on neither AutoFill allow-list. To ship Auto-Type in the direct download only, remove the condition from both `KeeForgeMac` and `KeeForgeMacTests` in `project.yml`; `project-direct.yml` keeps it.

Auto-Type types an entry's credentials into the app that was active before NextPass, as synthetic keystrokes. Model: KeePassXC's `AutoTypeMac`.

## Path of one Auto-Type

Menu ⇧⌘V / row context menu / detail toolbar → `AutoTypeCoordinator.start(entryID:in:)` (a submenu item of `AutoTypeMenu` passes its own one-field `sequence`) → `perform(entry:groupChain:fields:)`:

1. Enabled: `KPEntry.isAutoTypeEnabled(groupChain:)` (nearest explicit group value wins). The actions are already disabled for such entries (`DatabaseViewModel.isAutoTypeEnabled(forEntryID:)`); `perform` re-checks and reports `.disabled`.
2. Sequence: `AutoTypeSequence.effective(for:groupChain:)` — entry `DefaultSequence`, else the nearest group's, else `defaultSequence(for:)` — parsed by `AutoTypeSequenceParser`. Parse errors and `{S:…}` naming a missing field are reported before anything else happens. Empty → "nothing to type".
3. Target: the explicit one (hotkey), else `AutoTypeWorkspace.previousTarget`; never NextPass itself.
4. Permission: `AutoTypePermission` (`CGPreflightPostEventAccess`); missing → NextPass comes forward and sets `isShowingPermissionPrompt`, which `KeeForgeApp` presents as `AutoTypePermissionView`. Nothing is posted without it.
5. Touch ID: only when the sequence types the password or a protected custom field (`requiresAuthentication(for:)`) and the copy-password gate is on (`SettingsService.requireAuthenticationToCopyPasswords` + `BiometricService.canAuthenticateDeviceOwner`).
6. `fields()` is read after authentication (`DatabaseViewModel.autoTypeFieldResolver()`, nil once locked), and `AutoTypeFieldResolver.plan(for:entry:)` runs in a detached task: fields resolved (`{REF:}` as copying does, `{TOTP}` computed now), newlines → Enter, tabs → Tab.
7. Hand-off: `yieldActivation(to:)` + `activate(from:)`, then hide NextPass.
8. Typing task: 500 ms start delay, frontmost must be the target, Secure Event Input must be off, then the keyboard layout is read once (`Environment.keyboardLayout`, the target's input source) and every modified character must have a key on it — otherwise nothing is typed. Then each character / key with 25 ms between keys (`{DELAY=n}` changes it), re-checking the frontmost app before each one.

## Path of the global hotkey

KeyboardShortcuts key-up for `.autoType` (no default; recorded in Settings ▸ Security, stored by the package) → `AutoTypePickerViewModel.handleHotkey()`:

1. Target: the frontmost app, captured before anything activates. NextPass itself → beep, nothing else.
2. No unlocked database → park the target (`pendingLifetime`, 2 min), `BrowserBridgeConnector.presentForUnlock()`. `KeeForgeApp` calls `databaseDidUnlock()` when the active session reaches `.unlocked` (the picker then always shows) and `unlockDidCancel()` when it goes back to the list.
3. `AutoTypeMatcher.matches(for:in:)` over the unlocked databases (today the one active session; the matcher and view model take a list).
4. Exactly one match and `SettingsService.autoTypeAlwaysAsk` off → type at once. Otherwise the picker panel shows, even with zero matches, so the user can search.
5. A choice closes the panel and calls `AutoTypeCoordinator.start(entryID:in:sequence:target:)` with the association's sequence (nil → effective) and the captured target; the coordinator's path above runs unchanged from step 1. A target that quit meanwhile → `.targetQuit`.

Matching (`AutoTypeMatcher`, pure): candidates are entries with Auto-Type effectively enabled, not expired, outside the recycle bin. An association's pattern is tested against the app's localized name and its bundle ID — `//regex//` case-insensitive, matching anywhere (invalid → never); anything else must cover the whole string, `*` any run, case-insensitive (KeePassXC's rules, so `*Mozilla Firefox*` does not match the app name "Firefox"). Then the title containing the app name as a whole word (not flanked by letters or digits), then the URL host containing the bundle ID's last component or the app name as a whole word. One row per distinct sequence per entry: an empty association sequence, the title rule, and the URL rule all type the effective one, so they collapse into the first reason found. With a query, matches are filtered on title / user name / URL and every other eligible entry containing it follows under "All Entries".

## Files

- `AutoTypePlan.swift` — `AutoTypeSequence` (secret-free tokens, effective-sequence resolution, the Touch ID rule), `AutoTypePlan` (resolved steps: text, key + modifiers, delay, set-key-delay), `AutoTypeFieldResolver`, and `AutoTypeMenu` (`KPEntry.autoTypeMenu(groupChain:)`, the Perform Auto-Type submenu).
- `AutoTypeSequenceParser.swift` — KeePassXC's grammar: field placeholders, `{S:name}`, named keys and `{KEY n}` repeats (≤ 100), `{DELAY n}` (≤ 10 s), `{DELAY=n}` (≤ 500 ms), `+ ^ % #` (Shift, Control, Option, Command) on the next key or character, `~` as Enter, literal escapes, `{CLEARFIELD}` (⌘A, Backspace). Case-insensitive; unknown and out-of-scope placeholders are `AutoTypeSequenceError`s with a position.
- `AutoTypeKeyboardLayout.swift` — reverse lookup built from `UCKeyTranslate` over keycodes 0–127 with no modifier, Shift, Option, Option-Shift (dead keys skipped; plainest combination wins). Text goes out on its real keycode with the Unicode string attached, so remote-desktop and VM clients that read keycodes get the right key; characters with no key (emoji, CJK) fall back to keycode 0 + Unicode string. Modified characters (`^a`, `#z`) use the same table. Named keys use fixed `kVK_*` codes (Insert is `kVK_Help`). The table is injectable (`init(translate:)`) for tests.
- `AutoTypeEventPoster.swift` — `AutoTypeEventPosting` and the `CGEvent` poster: posts a layout keystroke (keycode, modifier flags, optional Unicode string) to the session tap, with explicit `flagsChanged` presses of the modifier keys around it (RDP/VM clients track modifier state from those). Modifier releases run in a `defer`, so a failed send never leaves one held; the event sink is injectable (`init(send:)`).
- `AutoTypePermission.swift` — the post-event privilege (the AX API is not used) and `IsSecureEventInputEnabled()`. Up to macOS 27.2 it shows under Privacy & Security ▸ Accessibility and `CGRequestPostEventAccess` prompts. From 27.3 (`requiresManualGrant`) it is Privacy & Security ▸ System & App Protection Override: the request shows no prompt and only lists NextPass behind the pane's + button, and the user must pick Override System Protections — the per-app Choose Apps grant covers accessibility requests, not posted events, and leaves `CGPreflightPostEventAccess` false. So `openSystemSettings()` sends the request first there, and the sheet and the Settings section show the manual steps with one button. The `Privacy_Accessibility` link opens the new pane.
- `AutoTypeTargetTracker.swift` — `AutoTypeWorkspace` and the `NSWorkspace` activation tracker that remembers the last app that is not NextPass. Started with `MacLockMonitor` in `KeeForgeApp`.
- `AutoTypeCoordinator.swift` — the flow above, with every system effect injected through `Environment` (fakes in `KeeForgeTests/AutoTypeCoordinatorTests.swift`). `perform` optionally takes an explicit sequence and target (the hotkey's).
- `AutoTypeMatcher.swift` — `AutoTypeDatabase`, `AutoTypeCandidate` (a picker row: entry, database, sequence, `Reason`), and the pure matching and search rules above.
- `AutoTypeHotkey.swift` — the only file importing KeyboardShortcuts: the `.autoType` name, `AutoTypeHotkeyRecorder` (Settings), and `AutoTypeHotkeyService`, which `KeeForgeApp` creates with the lock monitor and which wires the live `AutoTypePickerViewModel` environment (`../../ViewModels/AutoTypePickerViewModel.swift`).
- `AutoTypePickerPanel.swift` — the picker: a `.nonactivatingPanel` `NSPanel` that becomes key without activating NextPass (the target stays frontmost), floats over full-screen apps on every Space, and closes when it resigns key. Up / Down / Return / Escape are caught in the panel's `sendEvent` before the search field's editor sees them — an AppKit escape hatch like the workspace's `MacSearchFieldKeys`. Hosts the SwiftUI `AutoTypePickerView`.

## Rules

- The plan is resolved before focus moves and lives only in the typing task. The `appDeactivates` lock fires as NextPass hides; `handleLockTrigger(_:)` ignores that trigger so typing finishes from the plan. Every other `MacLockMonitor` trigger (screen lock, sleep, …) cancels typing at once, including during `{DELAY}`.
- A sequence never types partially because of its own content: parse errors, missing fields, and shortcuts the layout cannot press are all caught before the first keystroke.
- Failures after the hand-off (target changed, Secure Input, missing shortcut key) bring NextPass back before alerting; an alert from a hidden app is easy to miss.
- The picker shows entry titles and user names over another app; see `docs/macos-security-notes.md`.
- Covered by `KeeForgeTests/AutoTypeSequenceParserTests.swift`, `AutoTypePlanTests.swift`, `AutoTypeKeyboardLayoutTests.swift`, `AutoTypeCoordinatorTests.swift`, `AutoTypeMatcherTests.swift`, and `AutoTypePickerViewModelTests.swift` (`KeeForgeMacTests`). Typing into a real app, the hotkey itself, and the panel's keyboard handling are manual checks.

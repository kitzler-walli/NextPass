# Auto-Type

macOS only, and only when `KEEFORGE_AUTO_TYPE` is set (`KeeForgeMac` and `KeeForgeMacTests` in both `project.yml` and `project-direct.yml`). Every file is wrapped in `#if os(macOS) && KEEFORGE_AUTO_TYPE`, the folder is excluded from the iOS app target, and it is on neither AutoFill allow-list. To ship Auto-Type in the direct download only, remove the condition from both `KeeForgeMac` and `KeeForgeMacTests` in `project.yml`; `project-direct.yml` keeps it.

Auto-Type types an entry's credentials into the app that was active before NextPass, as synthetic keystrokes. Model: KeePassXC's `AutoTypeMac`.

## Path of one Auto-Type

Menu ⇧⌘V / row context menu / detail toolbar → `AutoTypeCoordinator.start(entryID:in:)` → `perform(entry:groupChain:fields:)`:

1. Enabled: `KPEntry.isAutoTypeEnabled(groupChain:)` (nearest explicit group value wins). The actions are already disabled for such entries (`DatabaseViewModel.isAutoTypeEnabled(forEntryID:)`); `perform` re-checks and reports `.disabled`.
2. Sequence: `AutoTypeSequence.effective(for:groupChain:)` — entry `DefaultSequence`, else the nearest group's, else `defaultSequence(for:)` — parsed by `AutoTypeSequenceParser`. Parse errors and `{S:…}` naming a missing field are reported before anything else happens. Empty → "nothing to type".
3. Target: `AutoTypeWorkspace.previousTarget`; never NextPass itself.
4. Permission: `AutoTypePermission` (`CGPreflightPostEventAccess`); missing → sets `isShowingPermissionPrompt`, which `KeeForgeApp` presents as `AutoTypePermissionView`. Nothing is posted without it.
5. Touch ID: only when the sequence types the password or a protected custom field (`requiresAuthentication(for:)`) and the copy-password gate is on (`SettingsService.requireAuthenticationToCopyPasswords` + `BiometricService.canAuthenticateDeviceOwner`).
6. `fields()` is read after authentication (`DatabaseViewModel.autoTypeFieldResolver()`, nil once locked), and `AutoTypeFieldResolver.plan(for:entry:)` runs in a detached task: fields resolved (`{REF:}` as copying does, `{TOTP}` computed now), newlines → Enter, tabs → Tab.
7. Hand-off: `yieldActivation(to:)` + `activate(from:)`, then hide NextPass.
8. Typing task: 500 ms start delay, frontmost must be the target, Secure Event Input must be off, then the keyboard layout is read once (`Environment.keyboardLayout`, the target's input source) and every modified character must have a key on it — otherwise nothing is typed. Then each character / key with 25 ms between keys (`{DELAY=n}` changes it), re-checking the frontmost app before each one.

## Files

- `AutoTypePlan.swift` — `AutoTypeSequence` (secret-free tokens, effective-sequence resolution, the Touch ID rule), `AutoTypePlan` (resolved steps: text, key + modifiers, delay, set-key-delay), `AutoTypeFieldResolver`.
- `AutoTypeSequenceParser.swift` — KeePassXC's grammar: field placeholders, `{S:name}`, named keys and `{KEY n}` repeats (≤ 100), `{DELAY n}` (≤ 10 s), `{DELAY=n}` (≤ 500 ms), `+ ^ % #` (Shift, Control, Option, Command) on the next key or character, `~` as Enter, literal escapes, `{CLEARFIELD}` (⌘A, Backspace). Case-insensitive; unknown and out-of-scope placeholders are `AutoTypeSequenceError`s with a position.
- `AutoTypeKeyboardLayout.swift` — reverse lookup built from `UCKeyTranslate` over keycodes 0–127 with no modifier, Shift, Option, Option-Shift (dead keys skipped; plainest combination wins). Text goes out on its real keycode with the Unicode string attached, so remote-desktop and VM clients that read keycodes get the right key; characters with no key (emoji, CJK) fall back to keycode 0 + Unicode string. Modified characters (`^a`, `#z`) use the same table. Named keys use fixed `kVK_*` codes (Insert is `kVK_Help`). The table is injectable (`init(translate:)`) for tests.
- `AutoTypeEventPoster.swift` — `AutoTypeEventPosting` and the `CGEvent` poster: posts a layout keystroke (keycode, modifier flags, optional Unicode string) to the session tap, with explicit `flagsChanged` presses of the modifier keys around it (RDP/VM clients track modifier state from those). Modifier releases run in a `defer`, so a failed send never leaves one held; the event sink is injectable (`init(send:)`).
- `AutoTypePermission.swift` — the post-event privilege (it shows under Privacy & Security ▸ Accessibility; the AX API is not used) and `IsSecureEventInputEnabled()`.
- `AutoTypeTargetTracker.swift` — `AutoTypeWorkspace` and the `NSWorkspace` activation tracker that remembers the last app that is not NextPass. Started with `MacLockMonitor` in `KeeForgeApp`.
- `AutoTypeCoordinator.swift` — the flow above, with every system effect injected through `Environment` (fakes in `KeeForgeTests/AutoTypeCoordinatorTests.swift`).

## Rules

- The plan is resolved before focus moves and lives only in the typing task. The `appDeactivates` lock fires as NextPass hides; `handleLockTrigger(_:)` ignores that trigger so typing finishes from the plan. Every other `MacLockMonitor` trigger (screen lock, sleep, …) cancels typing at once, including during `{DELAY}`.
- A sequence never types partially because of its own content: parse errors, missing fields, and shortcuts the layout cannot press are all caught before the first keystroke.
- Failures after the hand-off (target changed, Secure Input, missing shortcut key) bring NextPass back before alerting; an alert from a hidden app is easy to miss.
- Covered by `KeeForgeTests/AutoTypeSequenceParserTests.swift`, `AutoTypePlanTests.swift`, `AutoTypeKeyboardLayoutTests.swift`, and `AutoTypeCoordinatorTests.swift` (`KeeForgeMacTests`). Typing into a real app is a manual check.

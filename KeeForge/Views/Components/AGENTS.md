# Components Views

Reusable controls shared across the feature folders.

## Screen Map

- `FaviconView.swift` renders an entry's icon: a custom `Meta/CustomIcons` image, a cached/fetched favicon, or the standard-icon glyph fallback, drawn by `StandardIconView`.
- `StandardIconView.swift` draws a KDBX standard icon as an SF Symbol, and `GroupStandardIcon` wraps it for groups (folder fallback, trash can for the recycle bin; used by the iOS group rows, the Mac sidebar tree and the group editor). The colour is the accent colour, or a fixed colour per icon ID (`palettes`, taken from KeeForge) when Settings > Display > Colorful Icons (`SettingsService.colorfulIcons`, off by default) is on; it reads the setting through `@AppStorage` so open lists recolour at once. On a selected row's accent fill (`backgroundProminence == .increased`) the glyph is white either way, since accent-on-accent is unreadable. The icon pickers keep their own primary/accent selection colours.
- `PasswordInputRow.swift` owns editable password entry controls shared by master-password creation and entry editing; `usesPasswordAutoFill` (default on) drives both `textContentType` applications — the row's own and `passwordInputStyle(contentType:)`'s — so a row holding a non-password can turn password AutoFill off entirely. `PasswordDisplay.swift` owns read-only password reveal/display rows plus strength indicators. `EntryDetailView.swift`'s `ProtectedFieldRow` masks custom fields whose key is in `KPEntry.protectedStringKeys`, gates reveal and copy behind device-owner authentication, and is shared with the history viewer; identifiers `entry.copy.<normalized-key>` / `entry-history.copy.<normalized-key>` and `entry.protected-field.<normalized-key>.reveal` / `entry-history.protected-field.<normalized-key>.reveal`.
- `CopyConfirmationOverlay.swift` is `.copyConfirmation(trigger:)`, the green "Copied to Clipboard" banner every copyable row in entry detail, history, and the password generator lays over itself when its trigger changes (it reacts to changes only, so a row that appears after an earlier copy stays quiet). Identifier `copy-confirmation`.
- `MacStatusBar.swift` (macOS only) is the strip `KeeForgeApp` insets along the bottom of the window. It shows the clipboard-clear countdown from `ClipboardService.pendingClearCountdown` while a copy still owns the pasteboard. Identifier `status-bar.clipboard-countdown`.
- `ReadOnlyIndicator.swift` is the toolbar status for a database that cannot be edited, shared by the compact group list, the entry detail (iOS only — macOS states it once in the window toolbar the workspace owns), and the macOS workspace toolbar. Identifier `database.read-only-indicator`.

Shared UI shells and the folder-wide UI rules live in `../README.md`.

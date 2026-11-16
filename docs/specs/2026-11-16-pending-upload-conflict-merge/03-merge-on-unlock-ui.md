# Slice 03: Merge On Unlock, Plus List And Alert Entry Points

> Parent: [`epic.md`](./epic.md) · Depends on: 02

## Goal

Unlocking a database with a conflicted pending upload merges it automatically and tells the user what happened. The database list's conflict surfaces lead the user to that unlock.

## Scope

**In:**

- **Trigger on unlock.** After every successful unlock (password, key file, biometrics, iOS and Mac), if the database has conflicted markers, run slice 02's operation once.
  - "Once" is per unlock: a session never retries in a loop.
  - It must not delay showing the unlocked UI. The merge runs right after the unlock, and the user can browse meanwhile. Edits start a draft, which makes the merge skip until the next unlock (slice 02's clean-draft rule).
- **Trigger mid-session.** If the drainer flags a new conflict for the active session's database while it is unlocked and clean, run the same operation. Hook it beside the existing `onDatabasesDrained` → `refreshAfterExternalSave` wiring in `KeeForgeApp`, with a parallel hook for conflict IDs.
  - **Mac:** check the Mac app's equivalent wiring for the active session and wire it the same way.
- **Result UI in the database screen.** Reuse the merge-summary and merge-failure alert pattern from `SaveConflictAlert.swift`, as separate cases or a sibling modifier so it never collides with an open save conflict.
  - **Success:** "Merged a change saved through AutoFill", followed by the existing summary wording (entries added/updated…).
  - **Blocked:** explain the reason in plain words, and offer "Export Copy…" and "Discard Pending Upload…" (the fallbacks the user chose to keep) plus OK.
    - Old master key: "This change was saved before the master key was changed and can't be merged."
    - Attachments diverged.
    - Unreadable payload.
    - Missing payload: Discard only.
  - **Save failed** (offline, conflict, provider error): reuse the existing save-error presentation, and say the merge will be retried at the next unlock.
- **Database list.**
  - The "Pending Upload Conflict" alert gets "Merge…" as its first button. It opens the database; that open's unlock triggers the merge.
  - Rewrite the alert message so it no longer tells the user to merge in another KeePass app. Keep "Export Copy…", "Discard Pending Upload…" and "Cancel".
  - The row context menu gets "Merge pending upload…" next to "Discard pending upload", with the same action as the alert button.
  - The orange row badge text stays.
- **Read-only database.** The conflict alert explains that read-only must be turned off before the change can be merged. The Merge button is hidden.
- **Localization.** All new and changed strings go through the string catalogs, translated into `de`, `fr`, `es`, `zh-Hans`, `zh-Hant` and `ja`. Run `swift scripts/normalize-xcstrings.swift`.

**Out:**

- Any change to merge rules or marker handling (slices 01–02).

## Affected areas

- Modified:
  - `KeeForge/ViewModels/DatabaseViewModel.swift`: unlock hook; published result state for the alerts.
  - `KeeForge/ViewModels/DatabaseListViewModel.swift`: the alert message; a request-to-open for merge.
  - `KeeForge/Views/DatabaseList/DatabaseListView.swift`: alert buttons and row menu.
  - `KeeForge/Views/Entry/SaveConflictAlert.swift`, or a new sibling view for the pending-merge alerts.
  - `KeeForge/App/KeeForgeApp.swift`, plus the Mac app's equivalent, for the mid-session hook.
  - `KeeForge/Resources/Localizable.xcstrings`
  - `CHANGELOG.md`
- Docs: `KeeForge/Views/DatabaseList/AGENTS.md`, `KeeForge/Views/Entry/AGENTS.md` (if `SaveConflictAlert` changes), `KeeForge/App/AGENTS.md`.

## KeeForge bits

- **Targets:** all files are app-only (`KeeForge`, `KeeForgeMac`). There are no AutoFill-shared changes.
- **project.yml:** no changes, unless a new view file is added. Folder globs pick it up; run `xcodegen generate`.
- **Accessibility identifiers:**
  - Preserved: `pending-upload-conflict.export`, `pending-upload-conflict.discard`, `pending-upload-conflict.cancel`, `database-row.discard-pending-action`, `database-row.push-pending-action`, `merge-summary.ok`, `merge-failure.ok`.
  - New: `pending-upload-conflict.merge`, `database-row.merge-pending-action`, `pending-merge-summary.ok`, `pending-merge-failure.export`, `pending-merge-failure.discard`, `pending-merge-failure.ok`.

## Testing

- **Unit, `DatabaseViewModelTests.swift`:**
  - Unlock with a conflicted marker runs the merge exactly once and publishes a success result.
  - Unlock with only an old-master-key marker publishes the blocked result, with nothing written.
  - Unlock with no markers publishes nothing.
  - A mid-session conflict notification for the active, clean session runs the merge. With a dirty draft it does not.
- **Unit, `DatabaseListViewModelTests.swift`:**
  - The conflict alert's merge action requests opening that database.
  - A read-only reference yields the read-only message and no merge action.
- **Unit, `LocalizationTests`:** run after the catalog edit, on iOS and macOS.
- **UI, `KeeForgeUITests`:** one test, extending `SaveConflictMergeUITests` or a new `PendingUploadMergeUITests`. Under `-ui-testing`, a launch-environment seed creates a conflicted marker whose payload adds one entry, against a cloud test double whose head adds another. Unlock, assert the summary alert (`pending-merge-summary.ok`), and assert both entries are listed. Document the seed in `KeeForgeUITests/README.md`.
  - Run: `-only-testing:KeeForgeUITests/<that class>`
- **Mac:** per the `KeeForgeMac/README.md` table, the view-model tests above cover Mac behavior. No new Mac UI test. Re-run `MacScreenshotAuditUITests` only if a new alert layout appears in the walk.
- **Manual** (iPhone and Mac):
  1. Create a conflict: AutoFill-save while offline, edit elsewhere, come back online. Unlock, and see the summary. Check that both changes are present in another KeePass app.
  2. From the list alert, tap "Merge…" to unlock and merge.
  3. Mac local database: change the file externally after an AutoFill save, then unlock and merge.
  4. Rekey the database while a marker is conflicted; unlock and see the old-key message, with Export and Discard working.
- **Edge cases that apply:**
  - Biometric unlock path.
  - App backgrounded during the merge (the save must finish or leave the marker).
  - Lock during the merge.
  - Offline unlock: no merge, the badge stays, and no alert.

## Exit criteria

- [ ] Unit, localization and UI tests above pass; view-model tests also pass on `KeeForgeMac`.
- [ ] Manual checks done on iPhone and Mac.
- [ ] Accessibility identifiers preserved and the new ones documented in the folder `AGENTS.md`.
- [ ] CHANGELOG entry added under `## Unreleased`.
- [ ] No force unwraps; merge work stays off main.

## CHANGELOG entry

`- When a change saved through AutoFill conflicts with a newer copy of the database, NextPass now merges both when you unlock the database, instead of asking you to export and merge it elsewhere.`

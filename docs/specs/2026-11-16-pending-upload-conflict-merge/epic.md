# Epic: Merge Pending AutoFill Uploads In The App

## Summary

When a change saved through AutoFill can't be uploaded because the database changed in the meantime, the app shows a "pending upload conflict". Today the only ways out are exporting a copy and merging it in another KeePass app, or discarding the change. This epic resolves those conflicts inside NextPass. It reuses the record-level merge engine that already backs the "Merge Changes" save-conflict alert (`KeeForge/Models/KDBXMerger.swift`). It applies on iPhone, iPad and Mac, including the Mac's deferred writes for **local** databases.

## Clarified requirements

- **Q:** Merging needs the decrypted database, so it can only run while the database is unlocked in the app. How should it be triggered?
  **A:** Automatically on unlock. Unlocking a database that has a conflicted pending upload merges it, saves the result, and shows a short summary. The conflict alert and the database-row menu gain a "Merge…" action, which simply leads to unlock.
- **Q:** What about a pending upload saved under an older master key (the key changed after the AutoFill save)?
  **A:** Out of scope. Keep Export/Discard for that case, and explain why merging isn't possible.
- **Q:** What happens to the existing "Export Copy…" and "Discard Pending Upload…" options?
  **A:** Keep both as fallbacks. Merge becomes the primary action. Export and Discard stay for when a merge is blocked (diverged attachment pool, unreadable payload, old master key).
- **Implied by the request:** all app platforms (iOS, iPadOS, macOS). That includes Mac local-database deferred writes, whose conflict is "the file no longer hashes to the marker's `baseSHA512`".

## Stable Core Impact

None. `KDBXMerger.swift`, `KDBXParser.swift` and `KDBXWriter.swift` are used as they are. If an implementer finds they need to change a stable-core file, stop and raise it. A pending-upload conflict is the same two-copy reconciliation as a save conflict.

## Slice plan

| # | Slice | File | Depends on |
|---|-------|------|------------|
| 01 | Keep a conflicted payload durable | `01-durable-pending-payload.md` | — |
| 02 | Merge pending payloads into an unlocked session | `02-session-merge-of-pending-payloads.md` | 01 |
| 03 | Merge on unlock, plus list and alert entry points | `03-merge-on-unlock-ui.md` | 02 |

**Why this split:**

- **Slice 01** fixes a precondition that is a data-loss hazard on its own. Today a conflicted payload lives only at the shared-cache path. The first online open replaces that path with the remote bytes (`CloudSyncCoordinator.downloadLatestCopy`), which leaves the payload only in a rotating backup that keeps just 5 files. Nothing points from the marker to that backup. Slice 01 ships value alone, because Export and Discard become reliable.
- **Slice 02** is the merge-and-save operation as a view-model API. It is fully unit-testable with no UI.
- **Slice 03** wires the trigger and the user-facing surfaces.

Fewer slices would bundle a persistence invariant change with UI. More would split the view-model API from the code that calls it, which always land together.

## Cross-slice notes

- **Which side is which:**
  - The *local* side of the merge is the unlocked session's tree. It is the fresh remote head (cloud), or the file on disk (Mac local).
  - The *incoming* side is the marker's payload, parsed with the session's composite key and session key.
  - The writer re-emits the binary pool of the file it replaces, which is the session's file. So the pool check in `KDBXMerger` compares the session pool against the payload's pool. AutoFill never adds attachments, so these normally match.
- **Overwrite gate:**
  - The merged save goes through the existing save seams, gated on the session's `openTimeSHA512` (local) or `expectedCloudRevision` (cloud). No `reconciledRemoteSHA512` is needed, because the local side *is* the current head.
  - If the head moves again during the merge, the save conflicts as usual. The marker stays, and the merge retries at the next unlock. Never loop.
- **Marker lifecycle:**
  - A marker is dropped only after the merged bytes are durably written (uploaded, or applied to the local file), and only the markers that took part in the merge.
  - A marker enqueued by AutoFill while the merge runs must survive.
  - Dropping a marker also removes its durable payload copy (slice 01).
- **Threading:** parsing the payload, merging and writing all run off the main actor, the same way `mergeRemoteOffMain` does today.
- **Security:**
  - No new network calls, permissions or Keychain items.
  - The payload copy is ciphertext, and stays in the App Group under the same file protection as the shared cache.
  - Locking mid-merge abandons the result (`lockCycleID` check) and writes nothing.
  - Merging never runs in the AutoFill extension or in the background drainer. Both lack the composite key.
- **Rollout:** no flag. The behavior only triggers when a conflicted marker exists.
- **CHANGELOG** (owned by slice 03; slices 01–02 defer to it):
  `- When a change saved through AutoFill conflicts with a newer copy of the database, NextPass now merges both when you unlock the database, instead of asking you to export and merge it elsewhere.`

## Out of scope

- Pending uploads saved before a master-key change. These keep Export/Discard, with an explanatory message.
- Merging inside the AutoFill extension or during the background drain.
- Merging without unlocking (for example with a stored composite key and no user presence). Unlock stays the trigger.
- A per-record conflict chooser. The merge is automatic, newest-wins with history, like the existing "Merge Changes".
- KDBX 3.1 databases. They open read-only and never get AutoFill saves.
- Changes to `KDBXMerger` rules.

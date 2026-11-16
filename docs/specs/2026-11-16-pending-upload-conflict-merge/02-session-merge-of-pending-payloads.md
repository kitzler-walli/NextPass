# Slice 02: Merge Pending Payloads Into An Unlocked Session

> Parent: [`epic.md`](./epic.md) · Depends on: 01

## Goal

`DatabaseViewModel` can take every conflicted pending marker of its database, merge each payload into the unlocked session, save the result through the normal save path, and drop the merged markers. It reports a summary, or a typed reason it could not.

## Scope

**In:**

- **New entry point.** A new view-model operation, alongside `mergeAndSave()`, that resolves pending-upload conflicts for the open database. It runs only when all of these hold:
  - the state is unlocked
  - nothing is saving
  - the draft is clean
  - the reference is not read-only
  - for cloud databases, the session was opened on a fresh remote head, not the offline-cached fallback
- **Inputs.**
  - Conflicted markers for this database, in `createdAt` order.
  - Each payload is resolved through slice 01's API.
  - Skip any marker created before `lastMasterKeyChangeAt` and report it as "saved under an old master key". It stays conflicted.
- **Merge.**
  - Parse each payload with the session's composite key and session key (`kdfPolicy: .mainApp`), off the main actor.
  - Fold the payloads one after another into the session's tree with `KDBXMerger`. The session is the local side; the payload is the incoming side (see the epic's "Which side is which").
  - Reuse the parsing and blocker mapping from `mergeRemoteOffMain`. Do not write a second parser call path. If it needs restructuring to accept "incoming bytes", do that rather than duplicating it.
- **Failures are typed per marker:**
  - payload missing (slice 01's resolve found nothing)
  - payload unreadable with the current key
  - attachments diverged
  - saved under an old master key

  A failed marker is left conflicted. The other markers still merge.
- **Save.**
  - If at least one payload merged, write once through the existing local or cloud save seams. Gate on `openTimeSHA512` (local) or `expectedCloudRevision` (cloud).
  - Mac local databases use the local saver against the user's file, not the shared cache.
  - On success:
    - adopt the merged tree as the session state, the same way `mergeAndSave` adopts it
    - drop exactly the merged markers, and their copies
    - expose a summary for slice 03
  - A save conflict or error leaves every marker in place and the session unchanged.
- **No-op merge.** If the merger reports no changes (the payload's records are already in the head), drop the marker without writing.
- **Lock mid-merge:** abandon the result and write nothing.
- **Compatibility:** add a `KDBXCompatibilityTests` case. An AutoFill-shaped payload (one new entry) merged onto a diverged head must round-trip in the supported matrix. This is an AutoFill-save and cloud-save behavior change.

**Out:**

- Calling this operation (slice 03).
- Any UI.
- A per-record chooser.

## Affected areas

- Modified:
  - `KeeForge/ViewModels/DatabaseViewModel.swift`: the new operation; a small refactor of `mergeRemoteOffMain` to accept the incoming bytes; an injectable marker-listing/resolve seam next to the existing `pendingUploadMarkerCheck`.
  - `DatabaseMergeFailure`, or a sibling type, gains the pending-specific reasons.
- Possibly: a small `PendingUploadQueue` helper to drop a marker only if it still matches what was merged (by ID and payload SHA), so an AutoFill enqueue during the merge survives.
- Docs: `KeeForge/ViewModels/AGENTS.md` (the save, conflict and merge paragraph).

## KeeForge bits

- **Targets:** `DatabaseViewModel.swift` is app-only, for iOS and Mac. It is not in the AutoFill allow-lists; keep it that way.
- **project.yml:** no changes.
- **Accessibility identifiers:** N/A.

## Testing

- **Unit, `DatabaseViewModelTests.swift`** (compiles into `KeeForgeMacTests` too):
  - **Cloud happy path:** a session opened on a head that diverged from the payload's base gets both the head's and the payload's new entries after the merge. The marker is dropped, and the uploaded bytes reopen with both.
  - **Mac local path** (`#if os(macOS)` only if the seam is Mac-specific; otherwise shared): the file on disk ends up merged, and the marker is dropped.
  - **Two conflicted markers** both merge in one write.
  - **One marker merges and one is blocked** (attachments diverged): one write happens, only the merged marker is dropped, and the blocked one is reported.
  - **Marker older than `lastMasterKeyChangeAt`:** skipped, reported, nothing written.
  - **Payload missing:** reported, the marker is kept.
  - **No-op merge:** the marker is dropped and no save is attempted.
  - **Save conflict** because the head moved during the merge: every marker is kept, the session is unchanged, and no retry loop happens.
  - **Dirty draft, read-only reference, or offline-cached session:** does nothing.
  - **Lock during the merge:** nothing is written, and the session tree is not resurrected.
  - **AutoFill enqueues a new marker during the merge:** it survives.
  - **Idempotence:** running the operation twice in a row makes the second run a no-op.
- **Unit, `KDBXCompatibilityTests.swift`:** the AutoFill-payload-onto-diverged-head case.
- **Run:**
  - `-only-testing:KeeForgeTests/DatabaseViewModelTests -only-testing:KeeForgeTests/KDBXCompatibilityTests` on `KeeForge` and `KeeForgeMac`.
  - Then `ci_scripts/run_kdbx_compatibility_gate.sh` and `KDBX_COMPAT_SCHEME=KeeForgeMac ci_scripts/run_kdbx_compatibility_gate.sh`.
- **Integration / UI:** N/A. There is no caller until slice 03.
- **Manual:** N/A, for the same reason. Slice 03 covers it end to end.
- **Edge cases that apply:** locked DB, offline, large payload (KDF cost runs once per payload, so parse each payload once), concurrent AutoFill enqueue, read-only.

## Exit criteria

- [ ] Unit and compatibility tests pass on iOS and macOS; both compatibility gates are green.
- [ ] `KeeForge/ViewModels/AGENTS.md` updated.
- [ ] No force unwraps; secrets stay in `EncryptedValue`; parse, merge and write run off main.

## CHANGELOG entry

`N/A — covered by the epic's entry, lands with slice 03.`

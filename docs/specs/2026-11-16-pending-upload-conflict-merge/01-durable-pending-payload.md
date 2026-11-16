# Slice 01: Keep A Conflicted Payload Durable

> Parent: [`epic.md`](./epic.md) · Depends on: —

## Goal

Every pending-upload marker can always produce its payload bytes, even after a sync-down, an app save, or a backup prune has replaced the shared cache.

## Scope

**In:**

- **Marker-owned payload copy.** A marker gets its own copy of the payload: an encrypted file in the App Group, next to the marker, named after the marker.
- **When the copy is written.** Whenever a path is about to replace shared-cache bytes that a marker still covers, the bytes are first copied into the marker's copy. This holds for every path that already honors the marker-gated pre-overwrite backup:
  - `CloudSyncCoordinator.downloadLatestCopy`
  - `applyUploadedBytesAfterSave`
  - the local saver's shared-cache refresh, used on the Mac for local databases

  The drainer also writes the copy when it flags a marker conflicted while the cache still holds the payload.
- **Resolving the payload.** One queue-level API answers "give me this marker's payload". It returns the payload only if its SHA-512 equals the marker's recorded payload SHA (`openTimeSHA512`). It tries these sources in order:
  1. The marker's own copy.
  2. The shared cache, if it still hashes to the payload.
  3. The database's backup directory, scanned for a file with that hash. This recovers markers that went into conflict before this slice shipped, which real installs have today. That install base is the justification for this one fallback.
- **Discard path.** `discardConflictedPendingUploads` backs up from the resolved payload, not only from the live cache. It then removes the marker together with its copy.
- **Dropping a marker** in any path (drain success, supersession, discard) also deletes its copy. No orphaned copies.
- **Export Copy.** For a database with a conflicted marker, "Export Copy…" from the conflict alert exports the resolved payload. The device copy at that point may already be the remote. Check how `exportRequest = .currentCopy` reads its bytes today, and route conflict-alert exports to the payload.

**Out:**

- Merging (slice 02).
- Any change to when a marker is flagged conflicted.

## Affected areas

- Modified:
  - `KeeForge/Services/Cloud/PendingUploadQueue.swift`: payload copy write/resolve/remove.
  - `PendingUploadDrainer.swift`
  - `CloudSyncCoordinator.swift`: `downloadLatestCopy`, `discardConflictedPendingUploads`, `applyUploadedBytesAfterSave`.
  - `KeeForge/Services/Persistence/LocalDatabaseSaver.swift`: shared-cache refresh.
  - The export-copy source used by the database list.
- Docs: update `KeeForge/Services/Cloud/AGENTS.md`. The two-phase marker invariant gains "a marker's payload survives cache replacement".

## KeeForge bits

- **Targets:** `PendingUploadQueue.swift` is shared with both AutoFill targets. Keep it extension-safe; no new imports beyond Foundation/CryptoKit. The other files keep their existing membership.
- **project.yml:** no changes. No new files are expected; if one is added to a shared folder, keep the `KeeForgeAutoFill` and `KeeForgeMacAutoFill` allow-lists byte-identical. Then run `xcodegen generate`.
- **Accessibility identifiers:** N/A (no view changes).

## Testing

- **Unit, `PendingUploadQueueTests.swift`:**
  - Resolve returns the marker copy when the cache has been replaced.
  - Resolve falls back to the live cache when no copy exists.
  - Resolve finds a payload in the backup directory by hash for a legacy conflicted marker that has no copy.
  - Resolve returns nothing when no source matches the hash. It never returns bytes with a different SHA.
  - Dropping a marker removes its copy.
- **Unit, `CloudSyncCoordinatorTests.swift`:**
  - A sync-down over a cache with a covering marker leaves a copy that hashes to the marker's payload SHA, and the existing backup is still written.
  - The copy write failing aborts the sync-down without touching the cache, the same rule as a failed backup.
  - Discard after a sync-down still backs up the payload, and removes the marker and its copy.
- **Unit, `LocalDatabaseSaverTests.swift`** (Mac local): an app save that refreshes the shared cache while a local marker covers it leaves the payload recoverable.
- **Unit, `PendingUploadDrainerTests.swift`:** flagging a conflict with the payload still in the cache writes the copy. A successful drain removes it.
- **Run:**
  - `-only-testing:KeeForgeTests/PendingUploadQueueTests -only-testing:KeeForgeTests/CloudSyncCoordinatorTests -only-testing:KeeForgeTests/PendingUploadDrainerTests -only-testing:KeeForgeTests/LocalDatabaseSaverTests`
  - Then the same suites on `KeeForgeMac`.
- **Integration / UI:** N/A. The behavior is file plumbing that unit seams cover.
- **Manual:**
  1. On a device with a Dropbox database, AutoFill-save a new password while offline.
  2. Change the database elsewhere.
  3. Open the database in the app online, then use "Export Copy…" from the conflict alert. The export contains the AutoFill entry.
- **Edge cases that apply:**
  - The App Group is full or the write fails: no data is lost, and the operation fails loudly.
  - Two markers for one database: each gets its own copy.
  - A crash between the copy write and the cache replace: both still exist.

## Exit criteria

- [ ] Unit tests above pass on iOS and macOS.
- [ ] Manual check done.
- [ ] `KeeForge/Services/Cloud/AGENTS.md` updated.
- [ ] No force unwraps; no file IO on the main actor.

## CHANGELOG entry

`N/A — covered by the epic's entry, lands with slice 03.`

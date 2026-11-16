#if DEBUG
import CryptoKit
import Foundation
import os

/// UI-test seed, gated by `-ui-testing` + `UI_TEST_PENDING_UPLOAD_CONFLICT_JSON`:
/// turns the first seeded cloud database into a conflicted pending AutoFill
/// upload. The file the Dropbox double serves gains `headEntryTitle` (the
/// newer remote head, at the payload's `revByFileID` rev), and the shared
/// cache plus a conflicted marker based on `baseRev` hold a copy that gained
/// `payloadEntryTitle` instead — the state an AutoFill save leaves behind when
/// the remote moved before it could upload.
enum UITestPendingUploadConflictSeed {
    private static let environmentKey = "UI_TEST_PENDING_UPLOAD_CONFLICT_JSON"
    private static let headOverrides = OSAllocatedUnfairLock<[String: Data]>(initialState: [:])

    private struct Request: Decodable {
        let password: String
        let baseRev: String
        let headEntryTitle: String
        let payloadEntryTitle: String
    }

    static func headData(forFileID fileID: String) -> Data? {
        headOverrides.withLock { $0[fileID] }
    }

    static func applyIfRequested() {
        let processInfo = ProcessInfo.processInfo
        guard processInfo.arguments.contains("-ui-testing"),
              let rawValue = processInfo.environment[environmentKey],
              let request = try? JSONDecoder().decode(Request.self, from: Data(rawValue.utf8)),
              let reference = DatabaseListStore.databases.first(where: \.isCloudBacked),
              let fileID = reference.cloudSyncMetadata?.fileId,
              let baseData = UITestDropboxCloudProvider.seededFileData(for: fileID) else {
            return
        }

        do {
            let compositeKey = try KDBXCrypto.compositeKey(password: request.password, keyFileData: nil)
            let headData = try variant(of: baseData, adding: request.headEntryTitle, compositeKey: compositeKey)
            let payload = try variant(of: baseData, adding: request.payloadEntryTitle, compositeKey: compositeKey)

            try DatabaseListStore.cacheDatabaseCopy(payload, for: reference)
            // The cache now stands at `baseRev`, so the open downloads the head.
            if let metadata = reference.cloudSyncMetadata {
                _ = DatabaseListStore.updateCloudSyncMetadata(for: reference.id, ifUnchangedFrom: metadata) {
                    $0.remoteRev = request.baseRev
                }
            }
            let cachePath = try PendingUploadQueue.makeRelativeAppGroupPath(
                for: DatabaseListStore.cacheLocation(for: reference)
            )
            let marker = try PendingUploadQueue.enqueue(
                PendingUploadQueue.Marker(
                    databaseId: reference.id,
                    encryptedBytesCacheURL: cachePath,
                    openTimeSHA512: KDBXCrypto.sha512(payload),
                    expectedRev: request.baseRev,
                    createdAt: .now,
                    isConflicted: true,
                    baseRev: request.baseRev
                ),
                notifying: false
            )
            try PendingUploadQueue.preservePayload(payload, for: [marker])
            headOverrides.withLock { $0[fileID] = headData }
        } catch {
            assertionFailure("Pending-upload conflict seed failed: \(error)")
        }
    }

    private static func variant(of data: Data, adding entryTitle: String, compositeKey: SymmetricKey) throws -> Data {
        let sessionKey = SymmetricKey(size: .bits256)
        let parsed = try KDBXParser.parseWithMetaAndHeader(
            data: data,
            compositeKey: compositeKey,
            sessionKey: sessionKey,
            kdfPolicy: .mainApp
        )
        let visibleRoot = parsed.rootGroup.entries.isEmpty && parsed.rootGroup.groups.count == 1
            ? parsed.rootGroup.groups[0]
            : parsed.rootGroup
        visibleRoot.entries.append(KPEntry(title: entryTitle))
        return try KDBXWriter.write(
            rootGroup: parsed.rootGroup,
            meta: parsed.meta,
            compositeKey: compositeKey,
            header: parsed.header,
            sessionKey: sessionKey,
            kdfPolicy: .mainApp
        )
    }
}
#endif

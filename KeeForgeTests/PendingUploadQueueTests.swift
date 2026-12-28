import Foundation
import XCTest
@testable import KeeForge

final class PendingUploadQueueTests: XCTestCase {
    private var containerURL: URL!

    override func setUpWithError() throws {
        try super.setUpWithError()
        containerURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("PendingUploadQueueTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: containerURL, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: containerURL)
        containerURL = nil
        try super.tearDownWithError()
    }

    func test_enqueue_writesMarkerAtomically() throws {
        let environment = makeEnvironment { data, url in
            let tempURL = url.deletingLastPathComponent().appendingPathComponent(".partial-write.tmp", isDirectory: false)
            try data.write(to: tempURL, options: .atomic)
            try FileManager.default.removeItem(at: tempURL)
            throw CocoaError(.fileWriteUnknown)
        }
        let marker = makeMarker()

        XCTAssertThrowsError(try PendingUploadQueue.enqueue(marker, environment: environment))
        XCTAssertTrue(PendingUploadQueue.listMarkers(for: marker.databaseId, environment: environment).isEmpty)
    }

    func test_listMarkers_returnsAllForGivenDatabase() throws {
        let environment = makeEnvironment()
        let databaseA = UUID()
        let databaseB = UUID()

        _ = try PendingUploadQueue.enqueue(makeMarker(databaseId: databaseA, createdAt: Date(timeIntervalSince1970: 10)), environment: environment)
        _ = try PendingUploadQueue.enqueue(makeMarker(databaseId: databaseA, createdAt: Date(timeIntervalSince1970: 20)), environment: environment)
        _ = try PendingUploadQueue.enqueue(makeMarker(databaseId: databaseA, createdAt: Date(timeIntervalSince1970: 30)), environment: environment)
        _ = try PendingUploadQueue.enqueue(makeMarker(databaseId: databaseB, createdAt: Date(timeIntervalSince1970: 40)), environment: environment)

        XCTAssertEqual(PendingUploadQueue.listMarkers(for: databaseA, environment: environment).count, 3)
        XCTAssertEqual(PendingUploadQueue.listMarkers(for: databaseB, environment: environment).count, 1)
        XCTAssertEqual(PendingUploadQueue.listMarkers(environment: environment).count, 4)
    }

    /// A marker is a file on disk, and its path decides which bytes the
    /// drainer uploads, so it must stay inside the container.
    func test_resolveAppGroupURL_refusesAPathThatLeavesTheContainer() throws {
        let environment = makeEnvironment()
        let container = environment.appGroupContainerURL().standardizedFileURL.path

        let inside = try PendingUploadQueue.resolveAppGroupURL(for: "cloud-cache/a.kdbx", environment: environment)
        XCTAssertTrue(inside.standardizedFileURL.path.hasPrefix(container + "/"))

        for escaping in ["../outside.kdbx", "cloud-cache/../../outside.kdbx", ".."] {
            XCTAssertThrowsError(
                try PendingUploadQueue.resolveAppGroupURL(for: escaping, environment: environment),
                "\(escaping) left the container"
            )
        }
    }

    func test_drop_removesMarker_fromDisk() throws {
        let environment = makeEnvironment()
        let storedMarker = try PendingUploadQueue.enqueue(makeMarker(), environment: environment)

        try PendingUploadQueue.drop(storedMarker, environment: environment)

        XCTAssertFalse(FileManager.default.fileExists(atPath: storedMarker.fileURL.path))
        XCTAssertTrue(PendingUploadQueue.listMarkers(for: storedMarker.marker.databaseId, environment: environment).isEmpty)
    }

    func test_update_afterDrop_doesNotResurrectMarker() throws {
        // Models a concurrent drain that already dropped the marker: a late
        // `update`/`markConflicted` must fail rather than recreate the file and
        // leave a phantom pending upload behind.
        let environment = makeEnvironment()
        let storedMarker = try PendingUploadQueue.enqueue(makeMarker(), environment: environment)

        try PendingUploadQueue.drop(storedMarker, environment: environment)
        XCTAssertFalse(FileManager.default.fileExists(atPath: storedMarker.fileURL.path))

        var stale = storedMarker
        stale.marker.isConflicted = true

        XCTAssertThrowsError(try PendingUploadQueue.update(stale, environment: environment)) { error in
            XCTAssertEqual(error as? PendingUploadQueue.UpdateError, .markerNoLongerExists)
        }
        XCTAssertThrowsError(
            try PendingUploadQueue.markConflicted(stale, environment: environment)
        )

        XCTAssertFalse(FileManager.default.fileExists(atPath: storedMarker.fileURL.path))
        XCTAssertTrue(
            PendingUploadQueue.listMarkers(for: storedMarker.marker.databaseId, environment: environment).isEmpty
        )
    }

    func test_markConflicted_persistsAcrossRestart() throws {
        let environment = makeEnvironment()
        let storedMarker = try PendingUploadQueue.enqueue(makeMarker(), environment: environment)

        _ = try PendingUploadQueue.markConflicted(storedMarker, environment: environment)

        let reloadedMarker = try XCTUnwrap(
            PendingUploadQueue.listMarkers(for: storedMarker.marker.databaseId, environment: environment).first
        )
        XCTAssertTrue(reloadedMarker.marker.isConflicted)
    }

    func test_markerCodableRoundTrip() throws {
        let environment = makeEnvironment()
        let marker = makeMarker(isConflicted: true, baseRev: "rev-1")

        let encoded = try environment.encodeMarker(marker)
        let decoded = try environment.decodeMarker(encoded)

        XCTAssertEqual(decoded, marker)
        XCTAssertEqual(decoded.baseRev, "rev-1")
    }

    func test_markerDecodesLegacyJSONWithoutBaseRevOrIsConflicted() throws {
        // Markers persisted before `baseRev` and `isConflicted` existed must
        // keep decoding. `baseRev` decodes as nil (the drainer never
        // auto-rebases those), and the retired `lastSyncError` string is
        // ignored, leaving `isConflicted` false so the next drain re-derives
        // the verdict from its own gates.
        let databaseId = UUID()
        let legacyJSON = """
        {
          "databaseId" : "\(databaseId.uuidString)",
          "encryptedBytesCacheURL" : "cloud-cache/\(databaseId.uuidString).kdbx",
          "openTimeSHA512" : "\(Data("open-sha".utf8).base64EncodedString())",
          "expectedRev" : "rev-1",
          "createdAt" : 1000,
          "lastSyncError" : "Needs attention"
        }
        """

        let decoded = try JSONDecoder().decode(
            PendingUploadQueue.Marker.self,
            from: Data(legacyJSON.utf8)
        )

        XCTAssertEqual(decoded.databaseId, databaseId)
        XCTAssertEqual(decoded.openTimeSHA512, Data("open-sha".utf8))
        XCTAssertEqual(decoded.expectedRev, "rev-1")
        XCTAssertFalse(decoded.isConflicted)
        XCTAssertNil(decoded.baseRev)
    }

    func test_enqueue_withoutNotifying_postsNoDarwinNotification_untilExplicitPost() throws {
        let notificationCounter = Counter()
        let environment = makeEnvironment(onDarwinNotification: { notificationCounter.increment() })

        _ = try PendingUploadQueue.enqueue(makeMarker(), notifying: false, environment: environment)
        XCTAssertEqual(notificationCounter.value, 0)

        PendingUploadQueue.postEnqueuedNotification(environment: environment)
        XCTAssertEqual(notificationCounter.value, 1)

        _ = try PendingUploadQueue.enqueue(makeMarker(), environment: environment)
        XCTAssertEqual(notificationCounter.value, 2)
    }

    func test_dropMarkersWithPayloadSHA_dropsMatchesIncludingConflicted_keepsOthersAndExcluded() throws {
        let environment = makeEnvironment()
        let databaseId = UUID()
        let supersededSHA = Data("base-sha".utf8)

        let superseded = try PendingUploadQueue.enqueue(
            makeMarker(databaseId: databaseId, createdAt: Date(timeIntervalSince1970: 10), openTimeSHA512: supersededSHA),
            environment: environment
        )
        // A conflicted marker with the same recorded payload is equally
        // superseded — the SHA equality is the proof the conflict was spurious.
        let conflicted = try PendingUploadQueue.enqueue(
            makeMarker(
                databaseId: databaseId,
                createdAt: Date(timeIntervalSince1970: 20),
                isConflicted: true,
                openTimeSHA512: supersededSHA
            ),
            environment: environment
        )
        let differentPayload = try PendingUploadQueue.enqueue(
            makeMarker(databaseId: databaseId, createdAt: Date(timeIntervalSince1970: 30), openTimeSHA512: Data("other-sha".utf8)),
            environment: environment
        )
        let newMarker = try PendingUploadQueue.enqueue(
            makeMarker(databaseId: databaseId, createdAt: Date(timeIntervalSince1970: 40), openTimeSHA512: supersededSHA),
            environment: environment
        )
        let otherDatabase = try PendingUploadQueue.enqueue(
            makeMarker(createdAt: Date(timeIntervalSince1970: 50), openTimeSHA512: supersededSHA),
            environment: environment
        )

        PendingUploadQueue.dropMarkers(
            withPayloadSHA512: supersededSHA,
            for: databaseId,
            excluding: newMarker.id,
            environment: environment
        )

        let remainingIDs = Set(PendingUploadQueue.listMarkers(environment: environment).map(\.id))
        XCTAssertFalse(remainingIDs.contains(superseded.id))
        XCTAssertFalse(remainingIDs.contains(conflicted.id))
        XCTAssertTrue(remainingIDs.contains(differentPayload.id))
        XCTAssertTrue(remainingIDs.contains(newMarker.id))
        XCTAssertTrue(remainingIDs.contains(otherDatabase.id))
    }

    // MARK: - Payload copies

    func test_resolvePayload_returnsMarkerCopyAfterCacheIsReplaced() throws {
        let environment = makeEnvironment()
        let payload = Data("autofill-payload".utf8)
        let storedMarker = try enqueueMarker(coveringCache: payload, environment: environment)

        try PendingUploadQueue.preservePayload(payload, for: [storedMarker], environment: environment)
        try writeCache(Data("remote-bytes".utf8), for: storedMarker)

        let resolved = PendingUploadQueue.resolvePayload(
            for: storedMarker,
            backupDirectoryURL: nil,
            environment: environment
        )
        XCTAssertEqual(resolved, payload)
    }

    func test_resolvePayload_fallsBackToLiveCacheWithoutCopy() throws {
        let environment = makeEnvironment()
        let payload = Data("autofill-payload".utf8)
        let storedMarker = try enqueueMarker(coveringCache: payload, environment: environment)

        let resolved = PendingUploadQueue.resolvePayload(
            for: storedMarker,
            backupDirectoryURL: nil,
            environment: environment
        )
        XCTAssertEqual(resolved, payload)
    }

    func test_resolvePayload_findsLegacyConflictedPayloadInBackupDirectoryByHash() throws {
        let environment = makeEnvironment()
        let payload = Data("autofill-payload".utf8)
        let storedMarker = try enqueueMarker(coveringCache: payload, isConflicted: true, environment: environment)
        try writeCache(Data("remote-bytes".utf8), for: storedMarker)
        let backupDirectory = containerURL.appendingPathComponent("backups", isDirectory: true)
        try FileManager.default.createDirectory(at: backupDirectory, withIntermediateDirectories: true)
        try Data("older-backup".utf8).write(to: backupDirectory.appendingPathComponent("20260101-000000-000000.kdbx"))
        try payload.write(to: backupDirectory.appendingPathComponent("20260102-000000-000000.kdbx"))
        try Data("newer-backup".utf8).write(to: backupDirectory.appendingPathComponent("20260103-000000-000000.kdbx"))

        let resolved = PendingUploadQueue.resolvePayload(
            for: storedMarker,
            backupDirectoryURL: backupDirectory,
            environment: environment
        )
        XCTAssertEqual(resolved, payload)
    }

    func test_resolvePayload_returnsNilWhenNoSourceHashesToPayload() throws {
        let environment = makeEnvironment()
        let payload = Data("autofill-payload".utf8)
        let storedMarker = try enqueueMarker(coveringCache: payload, environment: environment)
        try writeCache(Data("remote-bytes".utf8), for: storedMarker)
        // A copy that no longer hashes to the payload is never returned.
        try Data("tampered".utf8).write(to: PendingUploadQueue.payloadCopyURL(for: storedMarker))
        let backupDirectory = containerURL.appendingPathComponent("backups", isDirectory: true)
        try FileManager.default.createDirectory(at: backupDirectory, withIntermediateDirectories: true)
        try Data("unrelated-backup".utf8).write(to: backupDirectory.appendingPathComponent("20260101-000000-000000.kdbx"))

        XCTAssertNil(PendingUploadQueue.resolvePayload(
            for: storedMarker,
            backupDirectoryURL: backupDirectory,
            environment: environment
        ))
    }

    func test_preservePayload_writesOneCopyPerCoveringMarkerOnly() throws {
        let environment = makeEnvironment()
        let payload = Data("autofill-payload".utf8)
        let first = try enqueueMarker(coveringCache: payload, environment: environment)
        let second = try PendingUploadQueue.enqueue(first.marker, environment: environment)
        let unrelated = try PendingUploadQueue.enqueue(
            makeMarker(databaseId: first.marker.databaseId, openTimeSHA512: Data("other-sha".utf8)),
            environment: environment
        )

        try PendingUploadQueue.preservePayload(payload, for: [first, second, unrelated], environment: environment)

        XCTAssertEqual(try Data(contentsOf: PendingUploadQueue.payloadCopyURL(for: first)), payload)
        XCTAssertEqual(try Data(contentsOf: PendingUploadQueue.payloadCopyURL(for: second)), payload)
        XCTAssertFalse(FileManager.default.fileExists(atPath: PendingUploadQueue.payloadCopyURL(for: unrelated).path))
        // The copy never shows up as a marker of its own.
        XCTAssertEqual(PendingUploadQueue.listMarkers(for: first.marker.databaseId, environment: environment).count, 3)
    }

    func test_preservePayload_writeFailureThrows() throws {
        var environment = makeEnvironment()
        environment.writePayloadCopyAtomically = { _, _ in throw CocoaError(.fileWriteOutOfSpace) }
        let payload = Data("autofill-payload".utf8)
        let storedMarker = try enqueueMarker(coveringCache: payload, environment: environment)

        XCTAssertThrowsError(try PendingUploadQueue.preservePayload(payload, for: [storedMarker], environment: environment))
    }

    func test_drop_removesMarkerAndItsPayloadCopy() throws {
        let environment = makeEnvironment()
        let payload = Data("autofill-payload".utf8)
        let storedMarker = try enqueueMarker(coveringCache: payload, environment: environment)
        try PendingUploadQueue.preservePayload(payload, for: [storedMarker], environment: environment)
        let copyURL = PendingUploadQueue.payloadCopyURL(for: storedMarker)
        XCTAssertTrue(FileManager.default.fileExists(atPath: copyURL.path))

        try PendingUploadQueue.drop(storedMarker, environment: environment)

        XCTAssertFalse(FileManager.default.fileExists(atPath: storedMarker.fileURL.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: copyURL.path))
    }

    func test_dropIfPayloadSHA_dropsMarkerAndCopyWhileItStillRecordsThatPayload() throws {
        let environment = makeEnvironment()
        let payload = Data("autofill-payload".utf8)
        let storedMarker = try enqueueMarker(coveringCache: payload, isConflicted: true, environment: environment)
        try PendingUploadQueue.preservePayload(payload, for: [storedMarker], environment: environment)

        XCTAssertTrue(PendingUploadQueue.drop(
            storedMarker,
            ifPayloadSHA512Is: KDBXCrypto.sha512(payload),
            environment: environment
        ))

        XCTAssertFalse(FileManager.default.fileExists(atPath: storedMarker.fileURL.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: PendingUploadQueue.payloadCopyURL(for: storedMarker).path))
    }

    func test_dropIfPayloadSHA_keepsAMarkerRewrittenWithAnotherPayload() throws {
        let environment = makeEnvironment()
        let payload = Data("autofill-payload".utf8)
        var storedMarker = try enqueueMarker(coveringCache: payload, environment: environment)
        storedMarker.marker.openTimeSHA512 = KDBXCrypto.sha512(Data("newer-payload".utf8))
        _ = try PendingUploadQueue.update(storedMarker, environment: environment)

        XCTAssertFalse(PendingUploadQueue.drop(
            storedMarker,
            ifPayloadSHA512Is: KDBXCrypto.sha512(payload),
            environment: environment
        ))

        XCTAssertTrue(FileManager.default.fileExists(atPath: storedMarker.fileURL.path))
    }

    func test_dropMarkersWithPayloadSHA_removesPayloadCopies() throws {
        let environment = makeEnvironment()
        let payload = Data("autofill-payload".utf8)
        let storedMarker = try enqueueMarker(coveringCache: payload, environment: environment)
        try PendingUploadQueue.preservePayload(payload, for: [storedMarker], environment: environment)

        PendingUploadQueue.dropMarkers(
            withPayloadSHA512: storedMarker.marker.openTimeSHA512,
            for: storedMarker.marker.databaseId,
            excluding: nil,
            environment: environment
        )

        XCTAssertFalse(FileManager.default.fileExists(atPath: PendingUploadQueue.payloadCopyURL(for: storedMarker).path))
    }

    private func enqueueMarker(
        coveringCache payload: Data,
        isConflicted: Bool = false,
        environment: PendingUploadQueue.Environment
    ) throws -> PendingUploadQueue.StoredMarker {
        let storedMarker = try PendingUploadQueue.enqueue(
            makeMarker(isConflicted: isConflicted, openTimeSHA512: KDBXCrypto.sha512(payload)),
            environment: environment
        )
        try writeCache(payload, for: storedMarker)
        return storedMarker
    }

    private func writeCache(_ data: Data, for storedMarker: PendingUploadQueue.StoredMarker) throws {
        let cacheURL = containerURL.appendingPathComponent(storedMarker.marker.encryptedBytesCacheURL)
        try FileManager.default.createDirectory(at: cacheURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: cacheURL, options: .atomic)
    }

    private func makeEnvironment(
        writeMarkerAtomically: (@Sendable (Data, URL) throws -> Void)? = nil,
        onDarwinNotification: (@Sendable () -> Void)? = nil
    ) -> PendingUploadQueue.Environment {
        let containerURL = self.containerURL!
        return PendingUploadQueue.Environment(
            appGroupContainerURL: { containerURL },
            createDirectory: { url in
                try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
            },
            listDirectory: { url in
                try FileManager.default.contentsOfDirectory(
                    at: url,
                    includingPropertiesForKeys: nil,
                    options: [.skipsHiddenFiles]
                )
            },
            readData: { url in
                try Data(contentsOf: url)
            },
            removeItem: { url in
                if FileManager.default.fileExists(atPath: url.path) {
                    try FileManager.default.removeItem(at: url)
                }
            },
            encodeMarker: { marker in
                try JSONEncoder().encode(marker)
            },
            decodeMarker: { data in
                try JSONDecoder().decode(PendingUploadQueue.Marker.self, from: data)
            },
            writeMarkerAtomically: writeMarkerAtomically ?? { data, url in
                try FileManager.default.createDirectory(
                    at: url.deletingLastPathComponent(),
                    withIntermediateDirectories: true
                )
                try data.write(to: url, options: .atomic)
            },
            writePayloadCopyAtomically: { data, url in
                try data.write(to: url, options: .atomic)
            },
            postDarwinNotification: onDarwinNotification ?? {}
        )
    }

    private func makeMarker(
        databaseId: UUID = UUID(),
        createdAt: Date = Date(timeIntervalSince1970: 1_000),
        expectedRev: String? = "rev-1",
        isConflicted: Bool = false,
        openTimeSHA512: Data = Data("open-sha".utf8),
        baseRev: String? = nil
    ) -> PendingUploadQueue.Marker {
        PendingUploadQueue.Marker(
            databaseId: databaseId,
            encryptedBytesCacheURL: "cloud-cache/\(databaseId.uuidString).kdbx",
            openTimeSHA512: openTimeSHA512,
            expectedRev: expectedRev,
            createdAt: createdAt,
            isConflicted: isConflicted,
            baseRev: baseRev
        )
    }

    private final class Counter: @unchecked Sendable {
        private let lock = NSLock()
        private var storage = 0

        var value: Int {
            lock.lock()
            defer { lock.unlock() }
            return storage
        }

        func increment() {
            lock.lock()
            storage += 1
            lock.unlock()
        }
    }
}

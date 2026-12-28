import XCTest
@testable import KeeForge

@MainActor
final class DatabaseExportServiceTests: XCTestCase {
    private var scratchDirectory: URL!

    override func setUp() async throws {
        try await super.setUp()
        DatabaseListStore.clearAll()
        scratchDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("DatabaseExportServiceTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: scratchDirectory, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        DatabaseListStore.documentsDirectoryOverride = nil
        DatabaseListStore.clearAll()
        if let scratchDirectory {
            try? FileManager.default.removeItem(at: scratchDirectory)
        }
        try await super.tearDown()
    }

    private static let kdbxMagic = Data([0x03, 0xD9, 0xA2, 0x9A, 0x67, 0xFB, 0x4B, 0xB5])
    private static let utc = TimeZone(secondsFromGMT: 0)!
    private static let fixedDate = Date(timeIntervalSince1970: 1_723_642_530) // 2024-08-14 13:35:30 UTC

    private func makeCloudReference(name: String = "personal.kdbx") -> DatabaseReference {
        DatabaseListStore.addCloud(
            provider: CloudProviderKind.dropbox.rawValue,
            accountId: "acct-export",
            file: CloudFile(
                id: "/Vaults/\(name)",
                name: name,
                path: "/Vaults/\(name)",
                isFolder: false,
                modifiedDate: nil,
                size: nil
            )
        )
    }

    private func makeLocalReference(filename: String, contents: Data) throws -> DatabaseReference {
        let url = scratchDirectory.appendingPathComponent(filename)
        try contents.write(to: url)
        return DatabaseReference(
            id: UUID(),
            nickname: nil,
            filename: filename,
            bookmarkData: try SecurityScopedBookmarkManager.makeBookmarkData(for: url),
            keyFileBookmarkData: nil,
            keyFileFilename: nil,
            isQuickLaunch: false,
            lastOpenedAt: nil,
            addedAt: .now,
            colorTag: nil,
            legacyKeychainFilename: nil
        )
    }

    // MARK: - Current copy

    func testExportCurrentCopyReturnsCachedBytesForCloudReference() async throws {
        let reference = makeCloudReference()
        let cached = Self.kdbxMagic + Data("cloud-cache-bytes".utf8)
        try DatabaseListStore.cacheDatabaseCopy(cached, for: reference)

        let payload = try await DatabaseExportService.exportCurrentCopy(
            for: reference,
            now: Self.fixedDate,
            timeZone: Self.utc
        )

        XCTAssertEqual(payload.data, cached)
        XCTAssertEqual(payload.suggestedFilename, "personal (NextPass copy 2024-08-14 133530).kdbx")
    }

    func testExportCurrentCopyReturnsFileBytesForLocalReference() async throws {
        let contents = Self.kdbxMagic + Data("local-file-bytes".utf8)
        let reference = try makeLocalReference(filename: "work.kdbx", contents: contents)

        let payload = try await DatabaseExportService.exportCurrentCopy(
            for: reference,
            now: Self.fixedDate,
            timeZone: Self.utc
        )

        XCTAssertEqual(payload.data, contents)
        XCTAssertEqual(payload.suggestedFilename, "work (NextPass copy 2024-08-14 133530).kdbx")
    }

    func testExportCurrentCopyReturnsFileBytesForDocumentsResidentReference() async throws {
        let documentsDirectory = scratchDirectory.appendingPathComponent("Documents", isDirectory: true)
        try FileManager.default.createDirectory(at: documentsDirectory, withIntermediateDirectories: true)
        DatabaseListStore.documentsDirectoryOverride = documentsDirectory

        let contents = Self.kdbxMagic + Data("documents-bytes".utf8)
        let fileURL = documentsDirectory.appendingPathComponent("resident.kdbx")
        try contents.write(to: fileURL)
        let reference = try DatabaseListStore.add(url: fileURL)
        XCTAssertTrue(reference.isDocumentsResident)

        let payload = try await DatabaseExportService.exportCurrentCopy(for: reference)

        XCTAssertEqual(payload.data, contents)
        XCTAssertTrue(payload.suggestedFilename.hasPrefix("resident (NextPass copy "))
        XCTAssertTrue(payload.suggestedFilename.hasSuffix(").kdbx"))
    }

    func testExportConflictedPendingUploadReturnsPayloadAfterCacheWasReplaced() async throws {
        let reference = makeCloudReference(name: "pending.kdbx")
        let payload = Self.kdbxMagic + Data("autofill-payload".utf8)
        try DatabaseListStore.cacheDatabaseCopy(payload, for: reference)
        let storedMarker = try PendingUploadQueue.enqueue(
            PendingUploadQueue.Marker(
                databaseId: reference.id,
                encryptedBytesCacheURL: PendingUploadQueue.makeRelativeAppGroupPath(
                    for: DatabaseListStore.cacheLocation(for: reference)
                ),
                openTimeSHA512: KDBXCrypto.sha512(payload),
                expectedRev: nil,
                createdAt: .now,
                isConflicted: true
            ),
            notifying: false
        )
        try PendingUploadQueue.preservePayload(payload, for: [storedMarker])
        try DatabaseListStore.cacheDatabaseCopy(Self.kdbxMagic + Data("remote".utf8), for: reference)

        let exported = try await DatabaseExportService.exportConflictedPendingUpload(for: reference)

        XCTAssertEqual(exported.data, payload)
    }

    func testExportConflictedPendingUploadFallsBackToCurrentCopyWithoutConflict() async throws {
        let reference = makeCloudReference(name: "settled.kdbx")
        let current = Self.kdbxMagic + Data("current".utf8)
        try DatabaseListStore.cacheDatabaseCopy(current, for: reference)

        let exported = try await DatabaseExportService.exportConflictedPendingUpload(for: reference)

        XCTAssertEqual(exported.data, current)
    }

    func testExportCurrentCopyThrowsWhenCloudCacheMissing() async {
        let reference = makeCloudReference(name: "uncached.kdbx")

        do {
            _ = try await DatabaseExportService.exportCurrentCopy(for: reference)
            XCTFail("Expected cloudCacheMissing")
        } catch let error as DatabaseExportError {
            XCTAssertEqual(error, .cloudCacheMissing)
            XCTAssertFalse(error.errorDescription?.isEmpty ?? true)
        } catch {
            XCTFail("Unexpected error \(error)")
        }
    }

    func testExportCurrentCopyThrowsWhenLocalFileUnavailable() async {
        let reference = DatabaseReference(
            id: UUID(),
            nickname: nil,
            filename: "missing.kdbx",
            bookmarkData: nil,
            keyFileBookmarkData: nil,
            keyFileFilename: nil,
            isQuickLaunch: false,
            lastOpenedAt: nil,
            addedAt: .now,
            colorTag: nil,
            legacyKeychainFilename: nil
        )

        do {
            _ = try await DatabaseExportService.exportCurrentCopy(for: reference)
            XCTFail("Expected localFileUnavailable")
        } catch let error as DatabaseExportError {
            XCTAssertEqual(error, .localFileUnavailable)
        } catch {
            XCTFail("Unexpected error \(error)")
        }
    }

    // MARK: - Backups

    func testShareStagingWritesUnderTheSuggestedNameAndCleansUp() throws {
        let directory = scratchDirectory.appendingPathComponent("share", isDirectory: true)
        let payload = DatabaseExportService.ExportPayload(data: Data("ciphertext".utf8), suggestedFilename: "Vault (NextPass copy).kdbx")

        let first = try DatabaseExportService.stageShareFile(payload, in: directory)
        let second = try DatabaseExportService.stageShareFile(payload, in: directory)

        XCTAssertEqual(first.lastPathComponent, "Vault (NextPass copy).kdbx")
        XCTAssertNotEqual(first, second, "Two shares of one database must not overwrite each other")
        XCTAssertEqual(try Data(contentsOf: first), payload.data)

        DatabaseExportService.removeShareFile(first, in: directory)
        XCTAssertFalse(FileManager.default.fileExists(atPath: first.deletingLastPathComponent().path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: second.path))

        DatabaseExportService.purgeShareFiles(in: directory)
        XCTAssertFalse(FileManager.default.fileExists(atPath: directory.path))
    }

    /// The filename comes from the database's own name, which a cloud server
    /// supplies. It must not steer the write, or the cleanup, out of the
    /// staging folder.
    func testShareStagingKeepsAHostileNameInsideItsFolder() throws {
        let directory = scratchDirectory.appendingPathComponent("share", isDirectory: true)
        let outside = scratchDirectory.appendingPathComponent("keep", isDirectory: true)
        try FileManager.default.createDirectory(at: outside, withIntermediateDirectories: true)
        let victim = outside.appendingPathComponent("victim.txt")
        try Data("keep me".utf8).write(to: victim)

        for name in ["../../keep/victim.txt", "..", ".", "", "a/b\\c:d.kdbx"] {
            let payload = DatabaseExportService.ExportPayload(data: Data("ciphertext".utf8), suggestedFilename: name)
            let staged = try DatabaseExportService.stageShareFile(payload, in: directory)
            XCTAssertEqual(
                staged.standardizedFileURL.deletingLastPathComponent().deletingLastPathComponent().path,
                directory.standardizedFileURL.path,
                "\(name) escaped the staging folder"
            )
            XCTAssertFalse(staged.lastPathComponent.contains("/"))
        }
        XCTAssertEqual(DatabaseExportService.shareFilename("a/b\\c:d.kdbx"), "a_b_c_d.kdbx")
        XCTAssertEqual(try Data(contentsOf: victim), Data("keep me".utf8))

        DatabaseExportService.removeShareFile(victim, in: directory)
        XCTAssertTrue(FileManager.default.fileExists(atPath: victim.path), "Only a staged file's own folder may be removed")
    }

    func testSafeFilenameKeepsOrdinaryNamesAndNeutralizesPaths() {
        XCTAssertTrue(SafeFilename.isSingleComponent("My Vault: 2026.kdbx"))
        for name in ["", ".", "..", "a/b.kdbx", "../vault.kdbx", "a\0b"] {
            XCTAssertFalse(SafeFilename.isSingleComponent(name), name)
        }
        XCTAssertEqual(SafeFilename.component("My Vault.kdbx", fallback: "x"), "My Vault.kdbx")
        XCTAssertEqual(SafeFilename.component("../../etc/vault.kdbx", fallback: "x"), ".._.._etc_vault.kdbx")
        XCTAssertEqual(SafeFilename.component("..", fallback: "Database.kdbx"), "Database.kdbx")
        XCTAssertEqual(SafeFilename.component("", fallback: "Database.kdbx"), "Database.kdbx")
    }

    func testBackupDateParsesSaverFilenameInUTC() throws {
        let date = try XCTUnwrap(DatabaseExportService.backupDate(fromFilename: "20240814-133530-000250.kdbx"))
        XCTAssertEqual(date.timeIntervalSince1970, 1_723_642_530.000250, accuracy: 0.000_001)
    }

    func testBackupDateRejectsMalformedFilenames() {
        for filename in [
            "20240814-133530.kdbx",
            "20240814-133530-000250.bak",
            "2024081-133530-000250.kdbx",
            "20241314-133530-000250.kdbx",
            "20240814-253530-000250.kdbx",
            "abcdefgh-133530-000250.kdbx",
            "conflict-copy.kdbx",
            "",
        ] {
            XCTAssertNil(DatabaseExportService.backupDate(fromFilename: filename), filename)
        }
    }

    func testBackupsListsNewestFirstWithParsedDates() throws {
        let reference = makeCloudReference(name: "backed.kdbx")
        let directory = DatabaseListStore.databaseBackupDirectoryURL(for: reference)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        for name in [
            "20240101-000000-000000.kdbx",
            "20240814-133530-000250.kdbx",
            "20240601-120000-000000.kdbx",
            "not-a-backup.kdbx",
            "ignored.txt",
        ] {
            try Data(name.utf8).write(to: directory.appendingPathComponent(name))
        }

        let backups = DatabaseExportService.backups(for: reference)

        XCTAssertEqual(
            backups.map(\.url.lastPathComponent),
            [
                "not-a-backup.kdbx",
                "20240814-133530-000250.kdbx",
                "20240601-120000-000000.kdbx",
                "20240101-000000-000000.kdbx",
            ]
        )
        XCTAssertNil(backups[0].createdAt)
        XCTAssertEqual(backups[1].createdAt?.timeIntervalSince1970 ?? 0, 1_723_642_530.000250, accuracy: 0.000_001)
        XCTAssertEqual(backups.map(\.id), backups.map(\.url))
    }

    func testBackupsIsEmptyWithoutBackupDirectory() {
        let reference = makeCloudReference(name: "fresh.kdbx")
        XCTAssertEqual(DatabaseExportService.backups(for: reference), [])
    }

    func testExportBackupReturnsBackupBytesWithSuggestedFilename() async throws {
        let reference = makeCloudReference(name: "backed.kdbx")
        let directory = DatabaseListStore.databaseBackupDirectoryURL(for: reference)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let contents = Self.kdbxMagic + Data("backup-bytes".utf8)
        try contents.write(to: directory.appendingPathComponent("20240814-133530-000250.kdbx"))

        let backup = try XCTUnwrap(DatabaseExportService.backups(for: reference).first)
        let payload = try await DatabaseExportService.exportBackup(backup, for: reference, timeZone: Self.utc)

        XCTAssertEqual(payload.data, contents)
        XCTAssertEqual(payload.suggestedFilename, "backed (backup 2024-08-14 133530).kdbx")
    }

    func testExportBackupThrowsWhenBackupIsGone() async {
        let reference = makeCloudReference(name: "backed.kdbx")
        let backup = DatabaseExportService.Backup(
            url: scratchDirectory.appendingPathComponent("20240814-133530-000250.kdbx"),
            createdAt: Self.fixedDate
        )

        do {
            _ = try await DatabaseExportService.exportBackup(backup, for: reference)
            XCTFail("Expected backupMissing")
        } catch let error as DatabaseExportError {
            XCTAssertEqual(error, .backupMissing)
        } catch {
            XCTFail("Unexpected error \(error)")
        }
    }

    // MARK: - Filename helpers

    func testCurrentCopyFilenameUsesLocalTimeZoneAndStripsExtension() {
        let reference = makeCloudReference(name: "Family Vault.KDBX")
        let berlin = TimeZone(identifier: "Europe/Berlin")!

        XCTAssertEqual(
            DatabaseExportService.currentCopyFilename(for: reference, date: Self.fixedDate, timeZone: berlin),
            "Family Vault (NextPass copy 2024-08-14 153530).kdbx"
        )
        XCTAssertEqual(
            DatabaseExportService.currentCopyFilename(for: reference, date: Self.fixedDate, timeZone: Self.utc),
            "Family Vault (NextPass copy 2024-08-14 133530).kdbx"
        )
    }

    func testCurrentCopyFilenameKeepsNameWithoutKdbxExtension() {
        let reference = makeCloudReference(name: "vault")

        XCTAssertEqual(
            DatabaseExportService.currentCopyFilename(for: reference, date: Self.fixedDate, timeZone: Self.utc),
            "vault (NextPass copy 2024-08-14 133530).kdbx"
        )
    }

    func testBackupFilenameUsesBackupCreationDate() {
        let reference = makeCloudReference(name: "personal.kdbx")
        let backup = DatabaseExportService.Backup(
            url: URL(fileURLWithPath: "/backups/20240814-133530-000250.kdbx"),
            createdAt: Self.fixedDate
        )
        let tokyo = TimeZone(identifier: "Asia/Tokyo")!

        XCTAssertEqual(
            DatabaseExportService.backupFilename(for: reference, backup: backup, timeZone: tokyo),
            "personal (backup 2024-08-14 223530).kdbx"
        )
    }

    func testBackupFilenameFallsBackToRawStemWhenDateUnknown() {
        let reference = makeCloudReference(name: "personal.kdbx")
        let backup = DatabaseExportService.Backup(
            url: URL(fileURLWithPath: "/backups/odd-name.kdbx"),
            createdAt: nil
        )

        XCTAssertEqual(
            DatabaseExportService.backupFilename(for: reference, backup: backup, timeZone: Self.utc),
            "personal (backup odd-name).kdbx"
        )
    }
}

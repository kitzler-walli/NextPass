import CryptoKit
import XCTest
@testable import KeeForge

final class QuickUnlockPolicyTests: XCTestCase {
    private let databaseID = UUID()
    private let day: TimeInterval = 24 * 60 * 60
    private var suiteName = ""
    private var defaults: UserDefaults!

    override func setUp() {
        super.setUp()
        suiteName = "QuickUnlockPolicyTests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        SettingsService.quickUnlockPasswordInterval = .never
        KeychainService.deleteCompositeKey(for: databaseID)
        QuickUnlockPolicy.removeMasterKeyEntry(for: databaseID)
        super.tearDown()
    }

    private func isDue(_ interval: SettingsService.QuickUnlockPasswordInterval, at now: Date) -> Bool {
        QuickUnlockPolicy.isMasterKeyDue(for: databaseID, interval: interval, now: now, in: defaults)
    }

    func testTheSettingDefaultsToNeverAndReadsAnUnknownValueAsAlways() {
        let key = "KeeForge.quickUnlockPasswordInterval"
        defer { AppGroupContainer.defaults.removeObject(forKey: key) }

        AppGroupContainer.defaults.removeObject(forKey: key)
        XCTAssertEqual(SettingsService.quickUnlockPasswordInterval, .never)
        XCTAssertTrue(QuickUnlockPolicy.storesKeys)
        AppGroupContainer.defaults.set("sometimes", forKey: key)
        XCTAssertEqual(SettingsService.quickUnlockPasswordInterval, .always)
        XCTAssertFalse(QuickUnlockPolicy.storesKeys)
    }

    func testNeverIsNeverDue() {
        QuickUnlockPolicy.recordMasterKeyEntry(for: databaseID, at: .distantPast, in: defaults)
        XCTAssertFalse(isDue(.never, at: .now))
    }

    func testAnIntervalIsDueOnceItHasPassedSinceTheLastEntry() {
        let now = Date.now
        QuickUnlockPolicy.recordMasterKeyEntry(for: databaseID, at: now, in: defaults)

        XCTAssertFalse(isDue(.fourteenDays, at: now.addingTimeInterval(13 * day)))
        XCTAssertTrue(isDue(.fourteenDays, at: now.addingTimeInterval(14 * day)))
        XCTAssertFalse(isDue(.thirtyDays, at: now.addingTimeInterval(14 * day)))

        QuickUnlockPolicy.recordMasterKeyEntry(for: databaseID, at: now.addingTimeInterval(14 * day), in: defaults)
        XCTAssertFalse(isDue(.fourteenDays, at: now.addingTimeInterval(15 * day)), "Entering the master key restarts the interval")
    }

    func testADatabaseWithoutAnEntryIsDueUnderAnIntervalAndABiometricUnlockDoesNotRestartIt() {
        let now = Date.now
        XCTAssertTrue(isDue(.fourteenDays, at: now))
        XCTAssertFalse(isDue(.never, at: now))

        QuickUnlockPolicy.recordMasterKeyEntry(for: databaseID, replacingExisting: false, at: now, in: defaults)
        XCTAssertFalse(isDue(.fourteenDays, at: now))
        QuickUnlockPolicy.recordMasterKeyEntry(
            for: databaseID, replacingExisting: false, at: now.addingTimeInterval(10 * day), in: defaults
        )
        XCTAssertTrue(isDue(.fourteenDays, at: now.addingTimeInterval(14 * day)), "A biometric unlock must not restart the interval")
    }

    func testAClockSetBackCannotStretchTheInterval() {
        let now = Date.now
        QuickUnlockPolicy.recordMasterKeyEntry(for: databaseID, at: now, in: defaults)
        // Another database's unlock on day 15 is the latest date seen.
        QuickUnlockPolicy.recordMasterKeyEntry(for: UUID(), at: now.addingTimeInterval(15 * day), in: defaults)

        XCTAssertTrue(isDue(.fourteenDays, at: now.addingTimeInterval(5 * day)))
    }

    func testAlwaysIsDueWithAndWithoutAnEntry() {
        XCTAssertTrue(isDue(.always, at: .now))
        QuickUnlockPolicy.recordMasterKeyEntry(for: databaseID, at: .now, in: defaults)
        XCTAssertTrue(isDue(.always, at: .now))
    }

    func testRemovingADatabaseDropsItsEntry() {
        QuickUnlockPolicy.recordMasterKeyEntry(for: databaseID, at: .now, in: defaults)
        XCTAssertFalse(isDue(.fourteenDays, at: .now))
        QuickUnlockPolicy.removeMasterKeyEntry(for: databaseID, in: defaults)
        XCTAssertTrue(isDue(.fourteenDays, at: .now))
    }

    /// A key overdue under the old interval must not survive a switch to a
    /// longer one.
    func testSelectingALongerIntervalDoesNotReviveAnOverdueKey() throws {
        let reference = DatabaseReference(
            id: databaseID, nickname: nil, filename: "Overdue.kdbx", bookmarkData: nil,
            keyFileBookmarkData: nil, keyFileFilename: nil, isQuickLaunch: false,
            lastOpenedAt: nil, addedAt: .now, colorTag: nil, legacyKeychainFilename: nil
        )
        DatabaseListStore.update(reference)
        defer { DatabaseListStore.remove(id: databaseID) }
        do {
            try KeychainService.storeCompositeKey(SymmetricKey(size: .bits256), for: databaseID)
        } catch {
            throw XCTSkip("Keychain writes are unavailable in the current test host: \(error)")
        }
        SettingsService.quickUnlockPasswordInterval = .fourteenDays
        QuickUnlockPolicy.recordMasterKeyEntry(for: databaseID, at: Date.now.addingTimeInterval(-20 * day))

        QuickUnlockPolicy.select(.never)

        XCTAssertEqual(SettingsService.quickUnlockPasswordInterval, .never)
        XCTAssertFalse(KeychainService.hasStoredKey(for: databaseID))
    }

    func testExpireIfDueDeletesTheSavedKeyOnlyWhenDue() throws {
        let reference = DatabaseReference(
            id: databaseID, nickname: nil, filename: "Due.kdbx", bookmarkData: nil,
            keyFileBookmarkData: nil, keyFileFilename: nil, isQuickLaunch: false,
            lastOpenedAt: nil, addedAt: .now, colorTag: nil, legacyKeychainFilename: nil
        )
        do {
            try KeychainService.storeCompositeKey(SymmetricKey(size: .bits256), for: databaseID)
        } catch {
            throw XCTSkip("Keychain writes are unavailable in the current test host: \(error)")
        }
        QuickUnlockPolicy.recordMasterKeyEntry(for: databaseID)

        SettingsService.quickUnlockPasswordInterval = .fourteenDays
        XCTAssertFalse(QuickUnlockPolicy.expireIfDue(reference))
        XCTAssertTrue(KeychainService.hasStoredKey(for: databaseID))

        SettingsService.quickUnlockPasswordInterval = .always
        XCTAssertTrue(QuickUnlockPolicy.expireIfDue(reference))
        XCTAssertFalse(KeychainService.hasStoredKey(for: databaseID))
    }
}

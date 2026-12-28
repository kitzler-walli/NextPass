import Foundation

/// Require Master Password: how long the saved unlock key behind Face ID and
/// Touch ID stays usable after the master key was last entered for a database.
/// Shared by the app and both AutoFill extensions, which read the setting and
/// the entry dates from the App Group.
enum QuickUnlockPolicy {
    private static let masterKeyEntriesKey = "KeeForge.quickUnlockMasterKeyEntries"

    /// Whether an unlock may save its key at all. Always keeps none.
    static var storesKeys: Bool {
        SettingsService.quickUnlockPasswordInterval != .always
    }

    /// `replacingExisting` is false for a biometric unlock, which only starts
    /// the interval for a key saved before the interval existed.
    static func recordMasterKeyEntry(
        for databaseID: UUID,
        replacingExisting: Bool = true,
        at date: Date = .now,
        in defaults: UserDefaults = AppGroupContainer.defaults
    ) {
        var entries = defaults.dictionary(forKey: masterKeyEntriesKey) ?? [:]
        guard replacingExisting || entries[databaseID.uuidString] == nil else { return }
        entries[databaseID.uuidString] = date
        defaults.set(entries, forKey: masterKeyEntriesKey)
    }

    static func removeMasterKeyEntry(for databaseID: UUID, in defaults: UserDefaults = AppGroupContainer.defaults) {
        guard var entries = defaults.dictionary(forKey: masterKeyEntriesKey),
              entries.removeValue(forKey: databaseID.uuidString) != nil else { return }
        defaults.set(entries, forKey: masterKeyEntriesKey)
    }

    /// A clock set back past the interval counts as due too, so moving the
    /// date cannot keep the saved key alive.
    static func isMasterKeyDue(
        for databaseID: UUID,
        interval: SettingsService.QuickUnlockPasswordInterval = SettingsService.quickUnlockPasswordInterval,
        now: Date = .now,
        in defaults: UserDefaults = AppGroupContainer.defaults
    ) -> Bool {
        if interval == .always { return true }
        guard let duration = interval.duration,
              let enteredAt = defaults.dictionary(forKey: masterKeyEntriesKey)?[databaseID.uuidString] as? Date else {
            return false
        }
        return abs(now.timeIntervalSince(enteredAt)) >= duration
    }

    /// Deletes the saved key once the master key is due, so it does not
    /// outlive the interval on disk. Returns whether it was due.
    @discardableResult
    static func expireIfDue(_ reference: DatabaseReference) -> Bool {
        guard isMasterKeyDue(for: reference.id) else { return false }
        KeychainService.deleteCompositeKey(for: reference.id)
        if let legacyFilename = reference.legacyKeychainFilename {
            KeychainService.deleteLegacyCompositeKey(forFilename: legacyFilename)
        }
        return true
    }

    /// After the interval was shortened or set to Always, so saved keys that
    /// are now due go at once rather than at their next use.
    static func expireDueKeys() {
        for reference in DatabaseListStore.databases {
            expireIfDue(reference)
        }
    }
}

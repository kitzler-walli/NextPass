import Foundation

/// Require Master Password: how long the saved unlock key behind Face ID and
/// Touch ID stays usable after the master key was last entered for a database.
/// Shared by the app and both AutoFill extensions, which read the setting and
/// the entry dates from the App Group.
enum QuickUnlockPolicy {
    private static let masterKeyEntriesKey = "KeeForge.quickUnlockMasterKeyEntries"
    /// The latest date any check has seen, so a clock set back cannot stretch
    /// an interval: time is measured from whichever is later, this or now.
    private static let latestObservedDateKey = "KeeForge.quickUnlockLatestObservedDate"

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
        observe(date, in: defaults)
        var entries = defaults.dictionary(forKey: masterKeyEntriesKey) ?? [:]
        guard replacingExisting || entries[databaseID.uuidString] == nil else { return }
        entries[databaseID.uuidString] = date
        defaults.set(entries, forKey: masterKeyEntriesKey)
    }

    private static func observe(_ date: Date, in defaults: UserDefaults) {
        if let latest = defaults.object(forKey: latestObservedDateKey) as? Date, latest >= date { return }
        defaults.set(date, forKey: latestObservedDateKey)
    }

    static func removeMasterKeyEntry(for databaseID: UUID, in defaults: UserDefaults = AppGroupContainer.defaults) {
        guard var entries = defaults.dictionary(forKey: masterKeyEntriesKey),
              entries.removeValue(forKey: databaseID.uuidString) != nil else { return }
        defaults.set(entries, forKey: masterKeyEntriesKey)
    }

    /// Under a 14- or 30-day interval a database with no recorded entry is
    /// due: `startIntervals` gives every database one when the interval is
    /// chosen, and every unlock that saves a key records one.
    static func isMasterKeyDue(
        for databaseID: UUID,
        interval: SettingsService.QuickUnlockPasswordInterval = SettingsService.quickUnlockPasswordInterval,
        now: Date = .now,
        in defaults: UserDefaults = AppGroupContainer.defaults
    ) -> Bool {
        if interval == .always { return true }
        guard let duration = interval.duration else { return false }
        guard let enteredAt = defaults.dictionary(forKey: masterKeyEntriesKey)?[databaseID.uuidString] as? Date else {
            return true
        }
        let latestObserved = defaults.object(forKey: latestObservedDateKey) as? Date ?? now
        return max(now, latestObserved).timeIntervalSince(enteredAt) >= duration
    }

    /// Starts the interval now for every database that has no entry yet: a
    /// key saved before an interval was first chosen.
    static func startIntervals(at date: Date = .now, in defaults: UserDefaults = AppGroupContainer.defaults) {
        for reference in DatabaseListStore.databases {
            recordMasterKeyEntry(for: reference.id, replacingExisting: false, at: date, in: defaults)
        }
    }

    /// Deletes the saved key once the master key is due, so it does not
    /// outlive the interval on disk. Returns whether it was due.
    @discardableResult
    static func expireIfDue(_ reference: DatabaseReference) -> Bool {
        observe(.now, in: AppGroupContainer.defaults)
        guard isMasterKeyDue(for: reference.id) else { return false }
        KeychainService.deleteCompositeKey(for: reference.id)
        if let legacyFilename = reference.legacyKeychainFilename {
            KeychainService.deleteLegacyCompositeKey(forFilename: legacyFilename)
        }
        return true
    }

    /// Deletes every saved key that is due under the selected interval.
    static func expireDueKeys() {
        for reference in DatabaseListStore.databases {
            expireIfDue(reference)
        }
    }

    /// The one way the setting is changed. Keys already due under the old
    /// interval go first, so a longer one cannot revive them; then keys the
    /// new interval makes due.
    static func select(_ interval: SettingsService.QuickUnlockPasswordInterval) {
        expireDueKeys()
        startIntervals()
        SettingsService.quickUnlockPasswordInterval = interval
        expireDueKeys()
    }
}

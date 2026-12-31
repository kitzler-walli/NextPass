import Foundation

enum SettingsService {
    // MARK: - Keys

    private enum Key {
        static let autoLockTimeout = "KeeForge.autoLockTimeout"
        static let lockOnBackground = "KeeForge.lockOnBackground"
        static let clipboardTimeout = "KeeForge.clipboardTimeout"
        static let autoUnlockWithFaceID = "KeeForge.autoUnlockWithFaceID"
        static let showWebsiteIcons = "KeeForge.showWebsiteIcons"
        static let showDatabaseUsageStats = "KeeForge.showDatabaseUsageStats"
        static let quickAutoFillEnabled = "KeeForge.quickAutoFillEnabled"
        static let autoFillCopyTOTP = "KeeForge.autoFillCopyTOTP"
        static let appearanceMode = "KeeForge.appearanceMode"
        static let macLockPolicy = "KeeForge.macLockPolicy"
        static let blockScreenCapture = "KeeForge.blockScreenCapture"
        static let blurWhenInactive = "KeeForge.blurWhenInactive"
        static let browserExtensionEnabled = "KeeForge.browserExtensionEnabled"
        static let requireAuthenticationToCopyPasswords = "KeeForge.requireAuthenticationToCopyPasswords"
        static let passwordGeneratorOptions = "KeeForge.passwordGeneratorOptions"
        static let autoTypeAlwaysAsk = "KeeForge.autoTypeAlwaysAsk"
        static let reopenLastEntryAfterUnlock = "KeeForge.reopenLastEntryAfterUnlock"
        static let searchProtectedFields = "KeeForge.searchProtectedFields"
        static let authenticationGracePeriod = "KeeForge.authenticationGracePeriod"
        static let quickUnlockPasswordInterval = "KeeForge.quickUnlockPasswordInterval"
    }

    static let appearanceModeDefaultsKey = Key.appearanceMode

    private static var sharedDefaults: UserDefaults {
        AppGroupContainer.defaults
    }

    // MARK: - Auto-Lock Timeout

    enum AutoLockTimeout: String, CaseIterable, Sendable {
        case immediately = "Immediately"
        case thirtySeconds = "30 Seconds"
        case oneMinute = "1 Minute"
        case fiveMinutes = "5 Minutes"
        case never = "Never"

        var seconds: TimeInterval? {
            switch self {
            case .immediately: 0
            case .thirtySeconds: 30
            case .oneMinute: 60
            case .fiveMinutes: 300
            case .never: nil
            }
        }

        var title: String {
            switch self {
            case .immediately: String(localized: "Immediately")
            case .thirtySeconds: String(localized: "30 Seconds")
            case .oneMinute: String(localized: "1 Minute")
            case .fiveMinutes: String(localized: "5 Minutes")
            case .never: String(localized: "Never")
            }
        }
    }

    // MARK: - Clipboard Timeout

    enum ClipboardTimeout: String, CaseIterable, Sendable {
        case tenSeconds = "10 Seconds"
        case thirtySeconds = "30 Seconds"
        case oneMinute = "1 Minute"

        var seconds: TimeInterval {
            switch self {
            case .tenSeconds: 10
            case .thirtySeconds: 30
            case .oneMinute: 60
            }
        }

        var title: String {
            switch self {
            case .tenSeconds: String(localized: "10 Seconds")
            case .thirtySeconds: String(localized: "30 Seconds")
            case .oneMinute: String(localized: "1 Minute")
            }
        }
    }

    // MARK: - macOS Lock Policy
    //
    // macOS has no single "backgrounded" moment to mirror iOS's lock-on-
    // background — apps deactivate constantly during window switching — so the
    // default maps to the deterministic "user walked away" events
    // `MacLockMonitor` observes: screen lock, screensaver, sleep, and
    // fast-user-switch resign.

    enum MacLockPolicy: String, CaseIterable, Sendable {
        case screenLockOrSleep = "screenLockOrSleep"
        case appDeactivates = "appDeactivates"

        var title: String {
            switch self {
            case .screenLockOrSleep:
                return String(localized: "When the Screen Locks or Sleeps")
            case .appDeactivates:
                return String(localized: "When NextPass Is Not the Active App")
            }
        }
    }

    static var macLockPolicy: MacLockPolicy {
        get {
            guard let raw = AppDefaults.standard.string(forKey: Key.macLockPolicy) else {
                return .screenLockOrSleep
            }
            return MacLockPolicy(rawValue: raw) ?? .screenLockOrSleep
        }
        set {
            AppDefaults.standard.set(newValue.rawValue, forKey: Key.macLockPolicy)
        }
    }

    // MARK: - Appearance Mode

    enum AppearanceMode: String, CaseIterable, Sendable {
        case system = "system"
        case light = "light"
        case dark = "dark"

        var title: String {
            switch self {
            case .system:
                return String(localized: "System Default")
            case .light:
                return String(localized: "Light")
            case .dark:
                return String(localized: "Dark")
            }
        }
    }

    // MARK: - Accessors

    static var appearanceMode: AppearanceMode {
        get {
            guard let raw = AppDefaults.standard.string(forKey: Key.appearanceMode) else {
                return .system
            }
            return AppearanceMode(rawValue: raw) ?? .system
        }
        set {
            AppDefaults.standard.set(newValue.rawValue, forKey: Key.appearanceMode)
        }
    }

    static var autoLockTimeout: AutoLockTimeout {
        get {
            guard let raw = AppDefaults.standard.string(forKey: Key.autoLockTimeout) else {
                return .immediately
            }
            return AutoLockTimeout(rawValue: raw) ?? .immediately
        }
        set {
            AppDefaults.standard.set(newValue.rawValue, forKey: Key.autoLockTimeout)
        }
    }

    /// App Group-shared so the AutoFill extensions bound their own copies with
    /// the same timeout the app uses. The value used to live in the app-local
    /// standard defaults, so a read that finds nothing in the group container
    /// falls back to the legacy value and migrates it once — existing users
    /// keep the timeout they picked.
    static var clipboardTimeout: ClipboardTimeout {
        get {
            if let raw = sharedDefaults.string(forKey: Key.clipboardTimeout) {
                return ClipboardTimeout(rawValue: raw) ?? .thirtySeconds
            }
            guard let legacyRaw = AppDefaults.standard.string(forKey: Key.clipboardTimeout) else {
                return .thirtySeconds
            }
            sharedDefaults.set(legacyRaw, forKey: Key.clipboardTimeout)
            return ClipboardTimeout(rawValue: legacyRaw) ?? .thirtySeconds
        }
        set {
            sharedDefaults.set(newValue.rawValue, forKey: Key.clipboardTimeout)
        }
    }

    /// Opt-in: after AutoFill fills a password for an entry that also has a
    /// verification code, the current code is copied to the clipboard so it can
    /// be pasted into OTP fields iOS does not recognize. iOS only — see the
    /// gate in `CredentialProviderCoordinator.completeRequest(with:)`.
    static var autoFillCopyTOTP: Bool {
        get {
            sharedDefaults.bool(forKey: Key.autoFillCopyTOTP)
        }
        set {
            sharedDefaults.set(newValue, forKey: Key.autoFillCopyTOTP)
        }
    }

    static var lockOnBackground: Bool {
        get {
            if AppDefaults.standard.object(forKey: Key.lockOnBackground) == nil {
                return true
            }
            return AppDefaults.standard.bool(forKey: Key.lockOnBackground)
        }
        set {
            AppDefaults.standard.set(newValue, forKey: Key.lockOnBackground)
        }
    }

    static var reopenLastEntryAfterUnlock: Bool {
        get {
            AppDefaults.standard.bool(forKey: Key.reopenLastEntryAfterUnlock)
        }
        set {
            AppDefaults.standard.set(newValue, forKey: Key.reopenLastEntryAfterUnlock)
        }
    }

    static var autoUnlockWithFaceID: Bool {
        get {
            sharedDefaults.bool(forKey: Key.autoUnlockWithFaceID)
        }
        set {
            sharedDefaults.set(newValue, forKey: Key.autoUnlockWithFaceID)
        }
    }

    static var showWebsiteIcons: Bool {
        get {
            sharedDefaults.bool(forKey: Key.showWebsiteIcons)
        }
        set {
            sharedDefaults.set(newValue, forKey: Key.showWebsiteIcons)
        }
    }

    static let colorfulIconsKey = "KeeForge.colorfulIcons"

    static var colorfulIcons: Bool {
        get {
            AppDefaults.standard.bool(forKey: colorfulIconsKey)
        }
        set {
            AppDefaults.standard.set(newValue, forKey: colorfulIconsKey)
        }
    }

    static var showDatabaseUsageStats: Bool {
        get {
            if AppDefaults.standard.object(forKey: Key.showDatabaseUsageStats) == nil {
                return true
            }
            return AppDefaults.standard.bool(forKey: Key.showDatabaseUsageStats)
        }
        set {
            AppDefaults.standard.set(newValue, forKey: Key.showDatabaseUsageStats)
        }
    }

    static var quickAutoFillEnabled: Bool {
        get {
            // Default to true — QuickType AutoFill should be on unless explicitly disabled
            if sharedDefaults.object(forKey: Key.quickAutoFillEnabled) == nil {
                return true
            }
            return sharedDefaults.bool(forKey: Key.quickAutoFillEnabled)
        }
        set {
            sharedDefaults.set(newValue, forKey: Key.quickAutoFillEnabled)
        }
    }

    // MARK: - Password Generator Options
    //
    // App Group-shared so the generator the extensions reach for matches the
    // settings last chosen in the app's generator sheet.

    static var passwordGeneratorOptions: PasswordGenerator.Options {
        get {
            guard let data = sharedDefaults.data(forKey: Key.passwordGeneratorOptions),
                  let stored = try? JSONDecoder().decode(PasswordGenerator.Options.self, from: data)
            else {
                return PasswordGenerator.Options()
            }
            return stored
        }
        set {
            guard let data = try? JSONEncoder().encode(newValue) else { return }
            sharedDefaults.set(data, forKey: Key.passwordGeneratorOptions)
        }
    }

    // MARK: - Block Screen Capture (macOS)
    //
    // macOS-only in the UI, but the key exists cross-platform so the setting
    // round-trips in shared tests; iOS shields via `UIScreen.isCaptured`
    // instead. App-local defaults, not the App Group — a per-device UI
    // preference, not extension state.

    static var blockScreenCapture: Bool {
        get {
            if AppDefaults.standard.object(forKey: Key.blockScreenCapture) == nil {
                return true
            }
            return AppDefaults.standard.bool(forKey: Key.blockScreenCapture)
        }
        set {
            AppDefaults.standard.set(newValue, forKey: Key.blockScreenCapture)
        }
    }

    // MARK: - Browser Extension (macOS)
    //
    // Whether NextPass listens for its browser extension at all. Off by
    // default, so a Mac that never installed the extension exposes nothing.

    static var browserExtensionEnabled: Bool {
        get { AppDefaults.standard.bool(forKey: Key.browserExtensionEnabled) }
        set { AppDefaults.standard.set(newValue, forKey: Key.browserExtensionEnabled) }
    }

    // MARK: - Blur When Inactive (macOS)
    //
    // Same storage rationale as `blockScreenCapture`.

    static var blurWhenInactive: Bool {
        get {
            if AppDefaults.standard.object(forKey: Key.blurWhenInactive) == nil {
                return true
            }
            return AppDefaults.standard.bool(forKey: Key.blurWhenInactive)
        }
        set {
            AppDefaults.standard.set(newValue, forKey: Key.blurWhenInactive)
        }
    }

    // MARK: - Search Protected Fields
    //
    // Whether in-app search matches a User Name, URL or Notes the database
    // marks protected. On by default, as in KeePassXC and KeePass 2. AutoFill
    // always matches them: it must keep finding protected user names.

    static var searchProtectedFields: Bool {
        get { AppDefaults.standard.object(forKey: Key.searchProtectedFields) as? Bool ?? true }
        set { AppDefaults.standard.set(newValue, forKey: Key.searchProtectedFields) }
    }

    // MARK: - Require Master Password

    /// How long Face ID and Touch ID keep unlocking a database after its
    /// master key was last entered. `QuickUnlockPolicy` enforces it; `.always`
    /// keeps no unlock key at all.
    enum QuickUnlockPasswordInterval: String, CaseIterable, Sendable {
        case always
        case fourteenDays
        case thirtyDays
        case never

        var duration: TimeInterval? {
            switch self {
            case .always: 0
            case .fourteenDays: 14 * 24 * 60 * 60
            case .thirtyDays: 30 * 24 * 60 * 60
            case .never: nil
            }
        }

        var title: String {
            switch self {
            case .always: String(localized: "Always")
            case .fourteenDays: String(localized: "Every 14 Days")
            case .thirtyDays: String(localized: "Every 30 Days")
            case .never: String(localized: "Never")
            }
        }
    }

    /// App Group-shared, so AutoFill follows the same interval. Never until
    /// the user picks one. An unreadable stored value reads as Always, the
    /// strictest choice.
    static var quickUnlockPasswordInterval: QuickUnlockPasswordInterval {
        get {
            guard let raw = sharedDefaults.string(forKey: Key.quickUnlockPasswordInterval) else { return .never }
            return QuickUnlockPasswordInterval(rawValue: raw) ?? .always
        }
        set {
            sharedDefaults.set(newValue.rawValue, forKey: Key.quickUnlockPasswordInterval)
        }
    }

    // MARK: - Authentication Grace Period

    /// How long after an unlock or a device-owner authentication a protected
    /// value can be revealed or copied without another prompt.
    /// `SecretAccessGate` enforces it.
    enum AuthenticationGracePeriod: String, CaseIterable, Sendable {
        case alwaysAsk
        case thirtySeconds
        case oneMinute
        case fiveMinutes
        case never

        /// How long a grant lasts. Always Ask's lasts no time at all; Never
        /// Ask's has no time limit and ends only when the session ends it.
        var duration: Duration? {
            switch self {
            case .alwaysAsk: .zero
            case .thirtySeconds: .seconds(30)
            case .oneMinute: .seconds(60)
            case .fiveMinutes: .seconds(300)
            case .never: nil
            }
        }

        var title: String {
            switch self {
            case .alwaysAsk: String(localized: "Always Ask")
            case .thirtySeconds: String(localized: "30 Seconds")
            case .oneMinute: String(localized: "1 Minute")
            case .fiveMinutes: String(localized: "5 Minutes")
            case .never: String(localized: "Never Ask")
            }
        }
    }

    /// Always Ask until the user picks a period, on every platform. An
    /// unreadable stored value reads as Always Ask too.
    static var authenticationGracePeriod: AuthenticationGracePeriod {
        get {
            AppDefaults.standard.string(forKey: Key.authenticationGracePeriod)
                .flatMap(AuthenticationGracePeriod.init(rawValue:)) ?? .alwaysAsk
        }
        set {
            AppDefaults.standard.set(newValue.rawValue, forKey: Key.authenticationGracePeriod)
        }
    }

    // MARK: - Copy Password Authentication
    //
    // Whether copying a password or protected field asks for Touch ID / Face
    // ID (or the device password) first. On by default; revealing a password
    // always asks.

    static var requireAuthenticationToCopyPasswords: Bool {
        get {
            AppDefaults.standard.object(forKey: Key.requireAuthenticationToCopyPasswords) as? Bool ?? true
        }
        set {
            AppDefaults.standard.set(newValue, forKey: Key.requireAuthenticationToCopyPasswords)
        }
    }

    // MARK: - Auto-Type Hotkey (macOS)
    //
    // Whether the hotkey always shows its picker, even for a single match.
    // On by default, as in KeePassXC. The hotkey itself lives in
    // KeyboardShortcuts' own storage.

    static var autoTypeAlwaysAsk: Bool {
        get { AppDefaults.standard.object(forKey: Key.autoTypeAlwaysAsk) as? Bool ?? true }
        set { AppDefaults.standard.set(newValue, forKey: Key.autoTypeAlwaysAsk) }
    }
}

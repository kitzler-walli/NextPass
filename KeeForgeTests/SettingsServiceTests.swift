import XCTest
@testable import KeeForge
#if canImport(AppKit)
import AppKit
#endif

final class SettingsServiceTests: XCTestCase {
    private let autoLockKey = "KeeForge.autoLockTimeout"
    private let lockOnBackgroundKey = "KeeForge.lockOnBackground"
    private let clipboardKey = "KeeForge.clipboardTimeout"
    private let autoUnlockWithFaceIDKey = "KeeForge.autoUnlockWithFaceID"
    private let showDatabaseUsageStatsKey = "KeeForge.showDatabaseUsageStats"
    private let quickAutoFillEnabledKey = "KeeForge.quickAutoFillEnabled"
    private let autoFillCopyTOTPKey = "KeeForge.autoFillCopyTOTP"
    private let appearanceModeKey = "KeeForge.appearanceMode"
    private let macLockPolicyKey = "KeeForge.macLockPolicy"
    private let blockScreenCaptureKey = "KeeForge.blockScreenCapture"
    private let blurWhenInactiveKey = "KeeForge.blurWhenInactive"
    private let passwordGeneratorOptionsKey = "KeeForge.passwordGeneratorOptions"

    private var sharedDefaults: UserDefaults {
        AppGroupContainer.defaults
    }

    override func setUp() {
        super.setUp()
        // `clipboardTimeout` now reads the App Group suite first and lazily
        // migrates the legacy standard-defaults value into it, so both stores
        // have to start clean or an earlier test's value decides this one.
        AppDefaults.standard.removeObject(forKey: clipboardKey)
        sharedDefaults.removeObject(forKey: clipboardKey)
        sharedDefaults.removeObject(forKey: autoFillCopyTOTPKey)
        sharedDefaults.removeObject(forKey: passwordGeneratorOptionsKey)
    }

    override func tearDown() {
        AppDefaults.standard.removeObject(forKey: autoLockKey)
        AppDefaults.standard.removeObject(forKey: lockOnBackgroundKey)
        AppDefaults.standard.removeObject(forKey: clipboardKey)
        AppDefaults.standard.removeObject(forKey: autoUnlockWithFaceIDKey)
        AppDefaults.standard.removeObject(forKey: showDatabaseUsageStatsKey)
        AppDefaults.standard.removeObject(forKey: appearanceModeKey)
        AppDefaults.standard.removeObject(forKey: macLockPolicyKey)
        AppDefaults.standard.removeObject(forKey: blockScreenCaptureKey)
        AppDefaults.standard.removeObject(forKey: blurWhenInactiveKey)
        sharedDefaults.removeObject(forKey: autoUnlockWithFaceIDKey)
        sharedDefaults.removeObject(forKey: quickAutoFillEnabledKey)
        sharedDefaults.removeObject(forKey: clipboardKey)
        sharedDefaults.removeObject(forKey: autoFillCopyTOTPKey)
        sharedDefaults.removeObject(forKey: passwordGeneratorOptionsKey)
        super.tearDown()
    }

    // MARK: - Defaults

    func testAutoLockTimeoutDefaultsToImmediately() {
        AppDefaults.standard.removeObject(forKey: autoLockKey)
        XCTAssertEqual(SettingsService.autoLockTimeout, .immediately)
    }

    func testClipboardTimeoutDefaultsToThirtySeconds() {
        AppDefaults.standard.removeObject(forKey: clipboardKey)
        XCTAssertEqual(SettingsService.clipboardTimeout, .thirtySeconds)
    }

    func testLockOnBackgroundDefaultsToOn() {
        AppDefaults.standard.removeObject(forKey: lockOnBackgroundKey)
        XCTAssertTrue(SettingsService.lockOnBackground)
    }

    func testAutoUnlockWithFaceIDDefaultsToOff() {
        sharedDefaults.removeObject(forKey: autoUnlockWithFaceIDKey)
        XCTAssertFalse(SettingsService.autoUnlockWithFaceID)
    }

    func testShowDatabaseUsageStatsDefaultsToOn() {
        AppDefaults.standard.removeObject(forKey: showDatabaseUsageStatsKey)
        XCTAssertTrue(SettingsService.showDatabaseUsageStats)
    }

    func testColorfulIconsDefaultsToOffAndPersists() {
        AppDefaults.standard.removeObject(forKey: SettingsService.colorfulIconsKey)
        XCTAssertFalse(SettingsService.colorfulIcons)

        SettingsService.colorfulIcons = true
        XCTAssertTrue(SettingsService.colorfulIcons)

        AppDefaults.standard.removeObject(forKey: SettingsService.colorfulIconsKey)
    }

    func testAppearanceModeDefaultsToSystem() {
        AppDefaults.standard.removeObject(forKey: appearanceModeKey)
        XCTAssertEqual(SettingsService.appearanceMode, .system)
    }

    // MARK: - Round-trip persistence

    func testAutoLockTimeoutPersists() {
        for value in SettingsService.AutoLockTimeout.allCases {
            SettingsService.autoLockTimeout = value
            XCTAssertEqual(SettingsService.autoLockTimeout, value, "Failed for \(value.rawValue)")
        }
    }

    func testClipboardTimeoutPersists() {
        for value in SettingsService.ClipboardTimeout.allCases {
            SettingsService.clipboardTimeout = value
            XCTAssertEqual(SettingsService.clipboardTimeout, value, "Failed for \(value.rawValue)")
        }
    }

    func testLockOnBackgroundPersists() {
        SettingsService.lockOnBackground = true
        XCTAssertTrue(SettingsService.lockOnBackground)

        SettingsService.lockOnBackground = false
        XCTAssertFalse(SettingsService.lockOnBackground)
    }

    func testAutoUnlockWithFaceIDPersists() {
        SettingsService.autoUnlockWithFaceID = true
        XCTAssertTrue(SettingsService.autoUnlockWithFaceID)

        SettingsService.autoUnlockWithFaceID = false
        XCTAssertFalse(SettingsService.autoUnlockWithFaceID)
    }

    func testShowDatabaseUsageStatsPersists() {
        SettingsService.showDatabaseUsageStats = true
        XCTAssertTrue(SettingsService.showDatabaseUsageStats)

        SettingsService.showDatabaseUsageStats = false
        XCTAssertFalse(SettingsService.showDatabaseUsageStats)
    }

    func testAppearanceModePersists() {
        for value in SettingsService.AppearanceMode.allCases {
            SettingsService.appearanceMode = value
            XCTAssertEqual(SettingsService.appearanceMode, value, "Failed for \(value.rawValue)")
        }
    }

    // MARK: - Seconds values

    func testAutoLockTimeoutSeconds() {
        XCTAssertEqual(SettingsService.AutoLockTimeout.immediately.seconds, 0)
        XCTAssertEqual(SettingsService.AutoLockTimeout.thirtySeconds.seconds, 30)
        XCTAssertEqual(SettingsService.AutoLockTimeout.oneMinute.seconds, 60)
        XCTAssertEqual(SettingsService.AutoLockTimeout.fiveMinutes.seconds, 300)
        XCTAssertNil(SettingsService.AutoLockTimeout.never.seconds)
    }

    func testClipboardTimeoutSeconds() {
        XCTAssertEqual(SettingsService.ClipboardTimeout.tenSeconds.seconds, 10)
        XCTAssertEqual(SettingsService.ClipboardTimeout.thirtySeconds.seconds, 30)
        XCTAssertEqual(SettingsService.ClipboardTimeout.oneMinute.seconds, 60)
    }

    // MARK: - Invalid raw value fallback

    func testAutoLockTimeoutFallsBackOnInvalidValue() {
        AppDefaults.standard.set("bogus", forKey: autoLockKey)
        XCTAssertEqual(SettingsService.autoLockTimeout, .immediately)
    }

    func testClipboardTimeoutFallsBackOnInvalidValue() {
        AppDefaults.standard.set("bogus", forKey: clipboardKey)
        XCTAssertEqual(SettingsService.clipboardTimeout, .thirtySeconds)
    }

    func testAppearanceModeFallsBackOnInvalidValue() {
        AppDefaults.standard.set("bogus", forKey: appearanceModeKey)
        XCTAssertEqual(SettingsService.appearanceMode, .system)
    }

    // MARK: - macOS Lock Policy

    func testMacLockPolicyDefaultsToScreenLockOrSleep() {
        AppDefaults.standard.removeObject(forKey: macLockPolicyKey)
        XCTAssertEqual(SettingsService.macLockPolicy, .screenLockOrSleep)
    }

    func testMacLockPolicyPersists() {
        for value in SettingsService.MacLockPolicy.allCases {
            SettingsService.macLockPolicy = value
            XCTAssertEqual(SettingsService.macLockPolicy, value, "Failed for \(value.rawValue)")
        }
    }

    func testMacLockPolicyFallsBackOnInvalidValue() {
        AppDefaults.standard.set("bogus", forKey: macLockPolicyKey)
        XCTAssertEqual(SettingsService.macLockPolicy, .screenLockOrSleep)
    }

    // MARK: - Quick AutoFill

    func testQuickAutoFillEnabledDefaultsToTrue() {
        sharedDefaults.removeObject(forKey: quickAutoFillEnabledKey)
        XCTAssertTrue(SettingsService.quickAutoFillEnabled)
    }

    func testQuickAutoFillEnabledPersists() {
        SettingsService.quickAutoFillEnabled = true
        XCTAssertTrue(SettingsService.quickAutoFillEnabled)

        SettingsService.quickAutoFillEnabled = false
        XCTAssertFalse(SettingsService.quickAutoFillEnabled)
    }

    func testQuickAutoFillEnabledUsesSharedDefaults() {
        SettingsService.quickAutoFillEnabled = true
        XCTAssertTrue(sharedDefaults.bool(forKey: quickAutoFillEnabledKey))

        SettingsService.quickAutoFillEnabled = false
        XCTAssertFalse(sharedDefaults.bool(forKey: quickAutoFillEnabledKey))
    }

    // MARK: - Copy verification code on AutoFill

    func testAutoFillCopyTOTPDefaultsToFalse() {
        sharedDefaults.removeObject(forKey: autoFillCopyTOTPKey)
        XCTAssertFalse(SettingsService.autoFillCopyTOTP, "Clipboard copy on AutoFill must be opt-in")
    }

    func testAutoFillCopyTOTPPersists() {
        SettingsService.autoFillCopyTOTP = true
        XCTAssertTrue(SettingsService.autoFillCopyTOTP)

        SettingsService.autoFillCopyTOTP = false
        XCTAssertFalse(SettingsService.autoFillCopyTOTP)
    }

    func testAutoFillCopyTOTPUsesSharedDefaults() {
        // The AutoFill extension reads this, so it must live in the App Group.
        SettingsService.autoFillCopyTOTP = true
        XCTAssertTrue(sharedDefaults.bool(forKey: autoFillCopyTOTPKey))
        XCTAssertNil(AppDefaults.standard.object(forKey: autoFillCopyTOTPKey))

        SettingsService.autoFillCopyTOTP = false
        XCTAssertFalse(sharedDefaults.bool(forKey: autoFillCopyTOTPKey))
    }

    // MARK: - Clipboard timeout App Group migration

    func testClipboardTimeoutWritesToSharedDefaults() {
        SettingsService.clipboardTimeout = .oneMinute
        XCTAssertEqual(
            sharedDefaults.string(forKey: clipboardKey),
            SettingsService.ClipboardTimeout.oneMinute.rawValue
        )
    }

    func testClipboardTimeoutMigratesLegacyStandardValue() {
        // Pre-migration installs stored this app-locally; the first read must
        // honor it and copy it into the App Group so AutoFill sees it too.
        AppDefaults.standard.set(
            SettingsService.ClipboardTimeout.tenSeconds.rawValue,
            forKey: clipboardKey
        )
        XCTAssertNil(sharedDefaults.string(forKey: clipboardKey), "Precondition: nothing in the group yet")

        XCTAssertEqual(SettingsService.clipboardTimeout, .tenSeconds)
        XCTAssertEqual(
            sharedDefaults.string(forKey: clipboardKey),
            SettingsService.ClipboardTimeout.tenSeconds.rawValue,
            "The legacy value must be migrated into the App Group suite"
        )
    }

    func testClipboardTimeoutSharedValueWinsOverLegacyValue() {
        AppDefaults.standard.set(
            SettingsService.ClipboardTimeout.tenSeconds.rawValue,
            forKey: clipboardKey
        )
        sharedDefaults.set(
            SettingsService.ClipboardTimeout.oneMinute.rawValue,
            forKey: clipboardKey
        )

        XCTAssertEqual(SettingsService.clipboardTimeout, .oneMinute)
        XCTAssertEqual(
            sharedDefaults.string(forKey: clipboardKey),
            SettingsService.ClipboardTimeout.oneMinute.rawValue,
            "A migrated-away legacy value must not overwrite the group value"
        )
    }

    // MARK: - Block Screen Capture

    func testBlockScreenCaptureDefaultsToOn() {
        AppDefaults.standard.removeObject(forKey: blockScreenCaptureKey)
        XCTAssertTrue(SettingsService.blockScreenCapture)
    }

    func testBlockScreenCapturePersists() {
        SettingsService.blockScreenCapture = false
        XCTAssertFalse(SettingsService.blockScreenCapture)

        SettingsService.blockScreenCapture = true
        XCTAssertTrue(SettingsService.blockScreenCapture)
    }

    func testBlockScreenCaptureUsesStandardDefaults() {
        // App-local (per-device UI preference), not App Group-shared.
        SettingsService.blockScreenCapture = false
        XCTAssertNil(sharedDefaults.object(forKey: blockScreenCaptureKey))
    }

    // MARK: - Blur When Inactive

    func testBlurWhenInactiveDefaultsToOn() {
        AppDefaults.standard.removeObject(forKey: blurWhenInactiveKey)
        XCTAssertTrue(SettingsService.blurWhenInactive)
    }

    func testBlurWhenInactivePersistsInStandardDefaults() {
        SettingsService.blurWhenInactive = false
        XCTAssertFalse(SettingsService.blurWhenInactive)
        XCTAssertNil(sharedDefaults.object(forKey: blurWhenInactiveKey))

        SettingsService.blurWhenInactive = true
        XCTAssertTrue(SettingsService.blurWhenInactive)
    }

    // MARK: - Browser Extension

    func testCopyingPasswordsRequiresAuthenticationByDefaultAndCanBeTurnedOff() {
        AppDefaults.standard.removeObject(forKey: "KeeForge.requireAuthenticationToCopyPasswords")
        defer { AppDefaults.standard.removeObject(forKey: "KeeForge.requireAuthenticationToCopyPasswords") }
        XCTAssertTrue(SettingsService.requireAuthenticationToCopyPasswords)

        SettingsService.requireAuthenticationToCopyPasswords = false
        XCTAssertFalse(SettingsService.requireAuthenticationToCopyPasswords)
    }

    func testBrowserExtensionIsOffByDefault() {
        AppDefaults.standard.removeObject(forKey: "KeeForge.browserExtensionEnabled")
        XCTAssertFalse(SettingsService.browserExtensionEnabled)
    }

    // MARK: - Password Generator Options

    func testPasswordGeneratorOptionsDefaultToGeneratorDefaults() {
        sharedDefaults.removeObject(forKey: passwordGeneratorOptionsKey)
        XCTAssertEqual(SettingsService.passwordGeneratorOptions, PasswordGenerator.Options())
    }

    func testPasswordGeneratorOptionsPersist() {
        let options = PasswordGenerator.Options(
            mode: .passphrase,
            wordCount: 8,
            separator: "::",
            length: 42,
            includeUppercase: false,
            includeLowercase: true,
            includeDigits: true,
            includeSymbols: false,
            excludeAmbiguous: false,
            excludedCharacters: "xyz"
        )

        SettingsService.passwordGeneratorOptions = options

        XCTAssertEqual(SettingsService.passwordGeneratorOptions, options)
    }

    func testPasswordGeneratorOptionsUseSharedDefaults() {
        // App Group-shared so the AutoFill extensions generate with the same
        // settings the app's generator sheet last used.
        SettingsService.passwordGeneratorOptions = PasswordGenerator.Options(length: 31)

        XCTAssertNotNil(sharedDefaults.object(forKey: passwordGeneratorOptionsKey))
        XCTAssertNil(AppDefaults.standard.object(forKey: passwordGeneratorOptionsKey))
    }

    func testPasswordGeneratorOptionsFallBackToDefaultsWhenStoredValueIsUnreadable() {
        sharedDefaults.set(Data("not json".utf8), forKey: passwordGeneratorOptionsKey)

        XCTAssertEqual(SettingsService.passwordGeneratorOptions, PasswordGenerator.Options())
    }

    func testPasswordGeneratorOptionsKeepStoredFieldsWhenOneIsMissing() {
        // A payload written before a newer option existed keeps the choices the
        // user did make instead of resetting every option.
        let stored = #"{"length":48,"includeUppercase":false,"includeLowercase":true,"includeDigits":true,"includeSymbols":false}"#
        sharedDefaults.set(Data(stored.utf8), forKey: passwordGeneratorOptionsKey)

        let options = SettingsService.passwordGeneratorOptions

        XCTAssertEqual(options.length, 48)
        XCTAssertFalse(options.includeUppercase)
        XCTAssertFalse(options.includeSymbols)
        XCTAssertTrue(options.excludeAmbiguous)
        XCTAssertEqual(options.mode, .characters)
        XCTAssertEqual(options.wordCount, 6)
        XCTAssertEqual(options.separator, "-")
        XCTAssertEqual(options.excludedCharacters, "")
    }

    // MARK: - Screen Protection Policy (macOS)

    #if os(macOS)
    func testWindowSharingTypeMapsToBlockCapture() {
        XCTAssertEqual(ScreenProtectionService.windowSharingType(blockCapture: true), .none)
        XCTAssertEqual(ScreenProtectionService.windowSharingType(blockCapture: false), .readOnly)
    }

    func testPrivacyCoverExcludesSettingsWindow() {
        // The Settings window shows no secrets and must not get the blur cover.
        XCTAssertFalse(ScreenProtectionService.shouldPrivacyCover(windowIdentifier: "com_apple_SwiftUI_Settings_window"))
        XCTAssertFalse(ScreenProtectionService.shouldPrivacyCover(windowIdentifier: "SettingsWindow"))
    }

    func testPrivacyCoverAppliesToVaultAndUnknownWindows() {
        XCTAssertTrue(ScreenProtectionService.shouldPrivacyCover(windowIdentifier: nil))
        XCTAssertTrue(ScreenProtectionService.shouldPrivacyCover(windowIdentifier: "com_apple_SwiftUI_Window-1"))
    }
    #endif

}

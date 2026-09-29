import XCTest

/// Captures the full App Store screenshot walkthrough against the fictional `screenshots`
/// fixture. Runs only opt-in — skipped by default so it does not add its
/// ~15+ s of hard `sleep()`-driven walkthrough (largely duplicating existing
/// smoke assertions) to every full `KeeForgeUITests` invocation, including
/// both RC release gates. Mirrors the `SCREENSHOT_AUDIT=1` gate
/// `KeeForgeMacUITests/MacScreenshotAuditUITests` already uses.
///
///     TEST_RUNNER_APPSTORE_SCREENSHOTS=1 xcodebuild test ... \
///         -only-testing:KeeForgeUITests/AppStoreScreenshots
///
/// `TEST_RUNNER_APPSTORE_SCREENSHOTS` must be a real environment variable set
/// on the `xcodebuild` process itself (Xcode strips the `TEST_RUNNER_` prefix
/// and forwards it into the test runner's environment) — passing it as a
/// trailing bare `KEY=value` argument does not work; verified empirically,
/// that form is silently ignored and the test skips as if unset.
///
/// Export the resulting attachments into `build/screenshots`, then run
/// `ci_scripts/make_appstore_screenshots.py` to composite the App Store-ready
/// images (see that script's header comment for the exact env var).
@MainActor
final class AppStoreScreenshots: KeeForgeUITestCase {
    override func setUp() async throws {
        guard ProcessInfo.processInfo.environment["APPSTORE_SCREENSHOTS"] == "1" else {
            throw XCTSkip("App Store screenshot capture runs only with APPSTORE_SCREENSHOTS=1")
        }
        try await super.setUp()
        executionTimeAllowance = 600
    }

    private enum ScreenshotName: String {
        case databaseList = "01-database-list"
        case vaultGroups = "02-vault-groups"
        case entryList = "03-entry-list"
        case entryDetail = "04-entry-detail"
        case generator = "05-password-generator"
        case search = "06-search"
    }

    private let demoPassword = "demo"

    override func configureLaunch(app: XCUIApplication) throws {
        // The search screen shows a results counter for UI tests; keep it out of published captures.
        app.launchEnvironment["UI_TEST_HIDE_SEARCH_RESULTS_COUNT"] = "1"
        // US format for dates and times in the published captures.
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
    }

    /// Fictional vault (TestFixtures/screenshots.kdbx): no real brand names, example.com domains,
    /// no cloud rows and no favicon fetching, so the captures can be published as they are.
    override var databaseFixtures: [DatabaseFixture] {
        [
            DatabaseFixture(resourceName: "screenshots", injectedFilename: "Personal.kdbx"),
            DatabaseFixture(resourceName: "screenshots", injectedFilename: "Family.kdbx"),
        ]
    }

    private func saveScreenshot(_ name: ScreenshotName) {
        sleep(1)
        let screenshot = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = name.rawValue
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func tapBackButton() {
        let toolbarIdentifiers = Set(["lock.button", "settings.button", "sort.menu", "Done"])

        let backButton = app.navigationBars.buttons.allElementsBoundByIndex.first { button in
            guard button.exists && button.isHittable else { return false }
            let identifier = button.identifier.trimmingCharacters(in: .whitespacesAndNewlines)
            let label = button.label.trimmingCharacters(in: .whitespacesAndNewlines)
            if toolbarIdentifiers.contains(identifier) || toolbarIdentifiers.contains(label) {
                return false
            }
            return true
        }

        if let backButton {
            backButton.tap()
            sleep(1)
        }
    }

    func testCaptureAllScreenshots() throws {
        XCTAssertTrue(waitForDatabaseList(timeout: 10), "Database rows should appear on the home screen")
        saveScreenshot(.databaseList)

        XCTAssertTrue(openFirstDatabaseFromListIfNeeded(), "Unlock sheet should appear after opening the first database")
        let passwordField = app.secureTextFields["unlock.password.field"]
        XCTAssertTrue(passwordField.waitForExistence(timeout: 5), "Password field should appear in unlock sheet")
        replaceText(in: passwordField, with: demoPassword)
        let unlockButton = app.buttons["unlock.button"]
        XCTAssertTrue(unlockButton.waitForExistence(timeout: 5))
        unlockButton.tap()
        XCTAssertTrue(waitForVaultToUnlock(), "Vault should unlock with the screenshot fixture password")
        sleep(2)
        saveScreenshot(.vaultGroups)

        let groups = app.buttons.matching(identifier: "group.navlink").allElementsBoundByIndex
        let personal = groups.first(where: { $0.label.contains("Personal") }) ?? groups.first(where: { $0.exists && $0.isHittable })
        XCTAssertNotNil(personal, "The Personal group should exist after unlock")
        personal?.tap()
        sleep(2)
        saveScreenshot(.entryList)

        let entries = app.buttons.matching(identifier: "entry.navlink").allElementsBoundByIndex
        let totpEntry = entries.first(where: { $0.label.contains("Garden Club") }) ?? entries.first(where: { $0.exists && $0.isHittable })
        XCTAssertNotNil(totpEntry, "Should find the Garden Club entry")
        totpEntry?.tap()
        sleep(1)
        let revealButton = app.buttons["entry.password.reveal"]
        if revealButton.waitForExistence(timeout: 3) && revealButton.isHittable {
            revealButton.tap()
            sleep(1)
        }
        saveScreenshot(.entryDetail)

        let editButton = app.buttons["entry-detail.edit"]
        XCTAssertTrue(editButton.waitForExistence(timeout: Self.ciElementTimeout), "Edit button should be visible from entry detail")
        editButton.tap()
        XCTAssertTrue(app.textFields["entry-edit.title-field"].waitForExistence(timeout: Self.ciElementTimeout), "Entry editor should appear")
        let generatorButton = app.buttons["entry-edit.password-generator-button"]
        if generatorButton.waitForExistence(timeout: 5) {
            generatorButton.tap()
            XCTAssertTrue(app.buttons["password-generator.regenerate"].waitForExistence(timeout: 5), "Generator should appear")
            sleep(1)
            saveScreenshot(.generator)
            let cancelGenerator = app.buttons.matching(NSPredicate(format: "label == 'Cancel'")).firstMatch
            if cancelGenerator.exists { cancelGenerator.tap(); sleep(1) }
        }
        let cancelButton = app.buttons["entry-edit.cancel"]
        if cancelButton.waitForExistence(timeout: 5) { cancelButton.tap(); sleep(1) }

        tapBackButton()
        tapBackButton()

        let searchField = app.searchFields.firstMatch
        // The iPad split view keeps search in the sidebar column; the iPhone flow captures it.
        guard searchField.waitForExistence(timeout: 5) else { return }
        searchField.tap()
        sleep(1)
        let activeSearchField = app.searchFields.firstMatch
        if activeSearchField.waitForExistence(timeout: 3) {
            activeSearchField.tap()
            sleep(1)
        }
        activeSearchField.typeText("book")
        sleep(2)
        let searchKey = app.keyboards.buttons.matching(NSPredicate(format: "label ==[c] 'search'")).firstMatch
        if searchKey.exists { searchKey.tap(); sleep(1) }
        saveScreenshot(.search)
    }
}

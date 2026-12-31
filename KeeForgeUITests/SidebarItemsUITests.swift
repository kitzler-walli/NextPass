import XCTest

// The Settings > Display > Sidebar switches, driven through launch-argument
// overrides of their stored values: All Entries and Verification Codes on,
// Recycle Bin off. `kitchen-sink.kdbx` has a real bin (`Trashed Login`) and a
// code-bearing entry (`TOTP Login`). See `TestFixtures/README.md`.
@MainActor
final class SidebarItemsUITests: UnlockedDatabaseUITestCase {
    override var databaseFixtureName: String { "kitchen-sink" }

    override func configureLaunch(app: XCUIApplication) throws {
        try super.configureLaunch(app: app)
        app.launchArguments += [
            "-KeeForge.sidebar.allEntries", "YES",
            "-KeeForge.sidebar.verificationCodes", "YES",
            "-KeeForge.sidebar.recycleBin", "NO",
        ]
    }

    func testSwitchedOnCollectionsListEntriesAndAHiddenRecycleBinIsGone() {
        unlockSuccessfully()

        let codesRow = collectionRow("verificationCodes")
        XCTAssertTrue(codesRow.waitForExistence(timeout: KeeForgeUITestCase.ciElementTimeout))
        XCTAssertTrue(collectionRow("allEntries").exists)
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "group-list.tags-row").firstMatch.exists)
        XCTAssertTrue(revealElement(groupRow(named: "Secrets")), "Ordinary groups stay listed")
        XCTAssertFalse(groupRow(named: "Recycle Bin").exists, "The hidden Recycle Bin was still listed")

        XCTAssertTrue(revealElement(codesRow, in: scrollableContainer(), direction: .down))
        tapElement(codesRow)
        XCTAssertTrue(searchResult(named: "TOTP Login").waitForExistence(timeout: KeeForgeUITestCase.ciElementTimeout))
        XCTAssertFalse(searchResult(named: "Alpha Login").exists, "An entry without a code was listed")
        let code = app.staticTexts.matching(identifier: "entry-row.totp-code").firstMatch
        XCTAssertTrue(code.exists, "The Verification Codes list did not show the current code")
        XCTAssertEqual(code.label.filter(\.isNumber).count, 6, "Expected a six-digit code, got: \(code.label)")

        app.navigationBars.buttons.firstMatch.tap()
        let allEntriesRow = collectionRow("allEntries")
        XCTAssertTrue(revealElement(allEntriesRow, in: scrollableContainer(), direction: .down))
        tapElement(allEntriesRow)
        XCTAssertTrue(searchResult(named: "Alpha Login").waitForExistence(timeout: KeeForgeUITestCase.ciElementTimeout))
        XCTAssertFalse(searchResult(named: "Trashed Login").exists, "A recycled entry was listed")
    }

    private func collectionRow(_ collection: String) -> XCUIElement {
        app.descendants(matching: .any)
            .matching(identifier: "group-list.collection-row.\(collection)")
            .firstMatch
    }
}

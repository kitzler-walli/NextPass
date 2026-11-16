import XCTest

// End-to-end merge of a conflicted pending AutoFill upload on unlock. Under
// `UI_TEST_PENDING_UPLOAD_CONFLICT_JSON` the app derives two copies of the
// seeded cloud database: the mock serves one that gained the head entry, and
// a conflicted marker holds one that gained the payload entry. Unlocking must
// merge both into the session and report it, listing the merged entry.
@MainActor
final class PendingUploadMergeUITests: CloudSyncBaseUITests {
    private let headEntryTitle = "Cloud Head Entry"
    private let payloadEntryTitle = "AutoFill Payload Entry"

    override var seedsCloudDatabaseOnLaunch: Bool { true }
    override var seededFileRevision: String? { "rev-head" }

    override func configureLaunch(app: XCUIApplication) throws {
        try super.configureLaunch(app: app)
        let seed = try JSONSerialization.data(withJSONObject: [
            "password": "testpassword123",
            "baseRev": "rev-base",
            "headEntryTitle": headEntryTitle,
            "payloadEntryTitle": payloadEntryTitle,
        ])
        app.launchEnvironment["UI_TEST_PENDING_UPLOAD_CONFLICT_JSON"] = String(decoding: seed, as: UTF8.self)
    }

    func testUnlockMergesConflictedPendingUploadWithNewerHead() {
        unlockSuccessfully()

        let summaryOK = app.buttons["pending-merge-summary.ok"].firstMatch
        XCTAssertTrue(
            summaryOK.waitForExistence(timeout: Self.ciElementTimeout),
            "AutoFill Change Merged summary did not appear"
        )
        let summaryText = app.alerts["AutoFill Change Merged"].staticTexts.allElementsBoundByIndex
            .map(\.label)
            .joined(separator: "\n")
        XCTAssertTrue(
            summaryText.contains("saved the result"),
            "Expected a merge that wrote both copies, got: \(summaryText)"
        )
        XCTAssertTrue(
            summaryText.contains("Added “\(payloadEntryTitle)”"),
            "Expected the summary to list the merged AutoFill entry, got: \(summaryText)"
        )
        XCTAssertFalse(
            summaryText.contains(headEntryTitle),
            "The cloud head's own entry is not a merged change, got: \(summaryText)"
        )
        summaryOK.tap()

        XCTAssertTrue(
            revealElement(entry(named: headEntryTitle)),
            "Entry from the newer cloud copy is missing after the merge"
        )
        XCTAssertTrue(
            revealElement(entry(named: payloadEntryTitle)),
            "Entry saved through AutoFill is missing after the merge"
        )
    }

    private func entry(named name: String) -> XCUIElement {
        app.descendants(matching: .any).matching(
            NSPredicate(format: "identifier == 'entry.navlink' AND label CONTAINS[c] %@", name)
        ).firstMatch
    }
}

import XCTest

/// Reopen Last Entry After Unlock selects the entry again; the entries column
/// has to scroll to it, or a selection far down the group stays out of sight.
/// Uses `long-list.kdbx`, the only fixture whose group outgrows the window.
@MainActor
final class MacReopenLastEntryUITests: MacUITestCase {
    override var databaseFixtures: [DatabaseFixture] {
        [DatabaseFixture(resourceName: "long-list", injectedFilename: "long-list.kdbx")]
    }

    override func configureLaunch(app: XCUIApplication) throws {
        insertLaunchArguments(["-KeeForge.reopenLastEntryAfterUnlock", "YES"], into: app)
    }

    func testReopenedEntryIsScrolledIntoView() {
        unlockSuccessfully()
        openGroup(named: "Many")
        openEntry(named: "Entry 01")
        for _ in 1..<60 {
            app.typeKey(XCUIKeyboardKey.downArrow, modifierFlags: [])
        }
        XCTAssertTrue(isVisible(entryNamed: "Entry 60"), "Arrow keys did not reach the last entry")

        typeCommandShortcut("l")
        XCTAssertTrue(waitForLockedState(), "⌘L did not lock the database")
        unlockSuccessfully()

        XCTAssertTrue(isVisible(entryNamed: "Entry 60"), "The reopened entry was not scrolled into view")
        XCTAssertFalse(isVisible(entryNamed: "Entry 01", timeout: 1), "The list did not scroll")
    }

    private func isVisible(entryNamed name: String, timeout: TimeInterval = 10) -> Bool {
        let query = app.descendants(matching: .any).matching(
            NSPredicate(
                format: "identifier == 'entry.navlink' AND (label CONTAINS[c] %@ OR value CONTAINS[c] %@)",
                name, name
            )
        )
        let deadline = Date().addingTimeInterval(timeout)
        repeat {
            if query.allElementsBoundByIndex.contains(where: { $0.exists && $0.isHittable && $0.frame.height > 1 }) {
                return true
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.25))
        } while Date() < deadline
        return false
    }
}

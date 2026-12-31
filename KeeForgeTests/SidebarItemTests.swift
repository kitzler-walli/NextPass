import XCTest
@testable import KeeForge

final class SidebarItemTests: XCTestCase {
    override func setUp() {
        super.setUp()
        clearStoredValues()
    }

    override func tearDown() {
        clearStoredValues()
        super.tearDown()
    }

    func testOnlyTagsAndRecycleBinShowByDefault() {
        XCTAssertEqual(
            SidebarItem.allCases.filter(\.isVisible),
            [.tags, .recycleBin]
        )
    }

    func testEachSwitchPersistsOnItsOwn() {
        SidebarItem.verificationCodes.isVisible = true
        SidebarItem.recycleBin.isVisible = false

        XCTAssertEqual(
            SidebarItem.allCases.filter(\.isVisible),
            [.verificationCodes, .tags]
        )
    }

    private func clearStoredValues() {
        for item in SidebarItem.allCases {
            AppDefaults.standard.removeObject(forKey: item.defaultsKey)
        }
    }
}

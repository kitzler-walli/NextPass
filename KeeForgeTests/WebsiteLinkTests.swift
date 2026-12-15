import XCTest
@testable import KeeForge

final class WebsiteLinkTests: XCTestCase {
    func testWebAddressesOpen() {
        XCTAssertEqual(WebsiteLink.openableURL("https://example.com/login")?.absoluteString, "https://example.com/login")
        XCTAssertEqual(WebsiteLink.openableURL("HTTP://example.com")?.absoluteString, "HTTP://example.com")
        XCTAssertEqual(WebsiteLink.openableURL(" example.com ")?.absoluteString, "https://example.com")
        XCTAssertEqual(WebsiteLink.openableURL("example.com:8443/admin")?.absoluteString, "https://example.com:8443/admin")
        XCTAssertEqual(WebsiteLink.openableURL("192.168.1.1")?.absoluteString, "https://192.168.1.1")
    }

    func testOtherSchemesAndTextDoNotOpen() {
        for value in [
            "", "   ", "file:///etc/passwd", "javascript:alert(1)", "mailto:a@example.com",
            "ssh://host", "androidapp://com.example.app", "otherapp://open", "https:", "https://",
            "two words", "example.com:abc",
        ] {
            XCTAssertNil(WebsiteLink.openableURL(value), value)
        }
    }
}

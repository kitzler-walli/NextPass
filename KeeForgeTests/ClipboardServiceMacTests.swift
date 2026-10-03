#if os(macOS)
import AppKit
import XCTest
@testable import KeeForge

@MainActor
final class ClipboardServiceMacTests: XCTestCase {
    private var savedClipboardTimeout: SettingsService.ClipboardTimeout!

    override func setUp() async throws {
        try await super.setUp()
        savedClipboardTimeout = SettingsService.clipboardTimeout
        SettingsService.clipboardTimeout = .oneMinute
    }

    override func tearDown() async throws {
        ClipboardService.clearOwnedContents()
        SettingsService.clipboardTimeout = savedClipboardTimeout
        try await super.tearDown()
    }

    func testCopyStartsCountdownForTheClipboardTimeout() {
        ClipboardService.copy("COUNTDOWN-PROBE")

        let interval = ClipboardService.pendingClearCountdown.interval
        XCTAssertEqual(interval?.duration, 60)
        XCTAssertEqual(interval?.start.timeIntervalSinceNow ?? -.infinity, 0, accuracy: 1)
    }

    func testClearingOwnedContentsEndsCountdown() {
        ClipboardService.copy("COUNTDOWN-PROBE")

        ClipboardService.clearOwnedContents()

        XCTAssertNil(ClipboardService.pendingClearCountdown.interval)
        XCTAssertNotEqual(NSPasteboard.general.string(forType: .string), "COUNTDOWN-PROBE")
    }

    func testCopyElsewhereEndsCountdownWithoutClearingIt() async throws {
        ClipboardService.copy("COUNTDOWN-PROBE")

        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString("USER-COPY", forType: .string)

        let deadline = Date.now.addingTimeInterval(3)
        while ClipboardService.pendingClearCountdown.interval != nil, Date.now < deadline {
            try await Task.sleep(for: .milliseconds(100))
        }
        XCTAssertNil(ClipboardService.pendingClearCountdown.interval)
        XCTAssertEqual(NSPasteboard.general.string(forType: .string), "USER-COPY")
    }
}
#endif

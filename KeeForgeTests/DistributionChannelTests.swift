import XCTest
@testable import KeeForge

/// The channel seam decides what a build is *allowed* to contain, so these
/// assertions are about the build itself, not about runtime state. They fail
/// loudly if the `KEEFORGE_DIRECT_DOWNLOAD` condition is ever set on the wrong
/// target — which would either ship Sparkle to the App Store or ship a direct
/// build without its updater.
final class DistributionChannelTests: XCTestCase {

    func testChannelMatchesCompilationCondition() {
        #if KEEFORGE_DIRECT_DOWNLOAD
        XCTAssertEqual(DistributionChannel.current, .directDownload)
        XCTAssertTrue(DistributionChannel.supportsInAppUpdates)
        #else
        XCTAssertEqual(DistributionChannel.current, .appStore)
        XCTAssertFalse(DistributionChannel.supportsInAppUpdates)
        #endif
    }

    /// The test host must match the project-generation channel. The normal
    /// unit-test scheme hosts the App Store app; a direct-only test run hosts
    /// the direct app and must not accidentally lose its updater.
    func testTestHostMatchesCompilationChannel() {
        #if KEEFORGE_DIRECT_DOWNLOAD
        XCTAssertEqual(DistributionChannel.current, .directDownload)
        #else
        XCTAssertEqual(DistributionChannel.current, .appStore)
        #endif
    }
}

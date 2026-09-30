#if os(macOS) && KEEFORGE_AUTO_TYPE
import XCTest
@testable import KeeForge

final class AutoTypeMatcherTests: XCTestCase {
    private static let slack = AutoTypeTarget(processIdentifier: 42, bundleIdentifier: "com.tinyspeck.slackmacgap", name: "Slack")
    private static let firefox = AutoTypeTarget(processIdentifier: 43, bundleIdentifier: "org.mozilla.firefox", name: "Firefox")
    private static let remoteDesktop = AutoTypeTarget(
        processIdentifier: 44,
        bundleIdentifier: "com.microsoft.rdc.macos",
        name: "Microsoft Remote Desktop"
    )

    private func database(_ entries: [KPEntry], groups: [KPGroup] = [], recycleBinUUID: UUID? = nil, name: String = "Main") -> AutoTypeDatabase {
        AutoTypeDatabase(
            id: UUID(),
            name: name,
            root: KPGroup(name: "Root", entries: entries, groups: groups, recycleBinUUID: recycleBinUUID)
        )
    }

    private func entry(
        title: String = "Server",
        url: String = "",
        associations: [KPAutoType.Association] = [],
        enabled: Bool = true,
        defaultSequence: String? = nil
    ) -> KPEntry {
        KPEntry(
            title: title,
            username: "alice",
            url: url,
            autoType: KPAutoType(enabled: enabled, defaultSequence: defaultSequence, associations: associations)
        )
    }

    private func matches(_ target: AutoTypeTarget, _ databases: AutoTypeDatabase...) -> [AutoTypeCandidate] {
        AutoTypeMatcher.matches(for: target, in: databases)
    }

    // MARK: - Associations

    func testWildcardAssociationMatchesTheAppName() {
        let rows = matches(Self.remoteDesktop, database([entry(associations: [.init(window: "*Remote Desktop")])]))

        XCTAssertEqual(rows.map(\.reason), [.window("*Remote Desktop")])
        XCTAssertNil(rows.first?.sequence)
    }

    func testWildcardAssociationMatchesTheBundleIdentifier() {
        let rows = matches(Self.remoteDesktop, database([entry(associations: [.init(window: "com.microsoft.rdc.*")])]))

        XCTAssertEqual(rows.map(\.reason), [.window("com.microsoft.rdc.*")])
    }

    func testWildcardPatternMustCoverTheWholeName() {
        XCTAssertFalse(AutoTypeMatcher.windowPattern("Remote", matches: "Microsoft Remote Desktop"))
        XCTAssertTrue(AutoTypeMatcher.windowPattern("*Remote*", matches: "Microsoft Remote Desktop"))
        XCTAssertFalse(AutoTypeMatcher.windowPattern("Slack.", matches: "Slacks"))
    }

    func testRegexAssociationMatches() {
        let rows = matches(Self.slack, database([entry(associations: [.init(window: "//^sla.k$//")])]))

        XCTAssertEqual(rows.count, 1)
    }

    func testInvalidRegexNeverMatches() {
        XCTAssertFalse(AutoTypeMatcher.windowPattern("//([a-//", matches: "Slack"))
        XCTAssertEqual(matches(Self.slack, database([entry(title: "x", associations: [.init(window: "//(//")])])), [])
    }

    func testMatchingIsCaseInsensitive() {
        XCTAssertTrue(AutoTypeMatcher.windowPattern("SLACK", matches: "slack"))
        XCTAssertTrue(AutoTypeMatcher.windowPattern("//SLACK//", matches: "Slack"))
        XCTAssertEqual(matches(Self.slack, database([entry(title: "SLACK")])).map(\.reason), [.title])
    }

    func testKeePassXCWindowTitlePatternMatchesOnlyWhenItAllowsTheBareAppName() {
        // App-name matching is coarser than window titles: a pattern written
        // for "Page – Mozilla Firefox" needs the app name inside its wildcards.
        XCTAssertEqual(matches(Self.firefox, database([entry(title: "x", associations: [.init(window: "*Mozilla Firefox*")])])), [])
        XCTAssertEqual(matches(Self.firefox, database([entry(title: "x", associations: [.init(window: "*Firefox*")])])).count, 1)
    }

    func testTwoAssociationsWithDifferentSequencesGiveTwoRows() {
        let rows = matches(Self.slack, database([entry(title: "x", associations: [
            .init(window: "Slack", keystrokeSequence: "{USERNAME}{ENTER}"),
            .init(window: "*slack*", keystrokeSequence: "{PASSWORD}{ENTER}"),
            .init(window: "slack", keystrokeSequence: "{USERNAME}{ENTER}"),
        ])]))

        XCTAssertEqual(rows.map(\.sequence), ["{USERNAME}{ENTER}", "{PASSWORD}{ENTER}"])
    }

    func testEmptyAssociationSequenceFallsBackToTheEffectiveSequence() {
        let rows = matches(Self.slack, database([entry(
            title: "Slack",
            associations: [.init(window: "Slack", keystrokeSequence: "")],
            defaultSequence: "{PASSWORD}"
        )]))

        // The association and the title both type the effective sequence: one row.
        XCTAssertEqual(rows.map(\.reason), [.window("Slack")])
        XCTAssertEqual(rows.map(\.sequence), [nil])
    }

    // MARK: - Title and URL

    func testTitleMatchesTheAppNameAsAWholeWord() {
        XCTAssertEqual(matches(Self.slack, database([entry(title: "Slack")])).count, 1)
        XCTAssertEqual(matches(Self.slack, database([entry(title: "Slack work")])).count, 1)
        XCTAssertEqual(matches(Self.slack, database([entry(title: "Sla")])), [])
        XCTAssertEqual(matches(Self.slack, database([entry(title: "Slacker")])), [])
    }

    func testURLHostMatchesTheBundleIdentifierOrTheAppName() {
        let byBundle = AutoTypeTarget(processIdentifier: 1, bundleIdentifier: "com.example.github", name: "Desktop")
        XCTAssertEqual(matches(byBundle, database([entry(title: "x", url: "https://github.com/login")])).map(\.reason), [.url])
        XCTAssertEqual(matches(Self.slack, database([entry(title: "x", url: "app.slack.com")])).map(\.reason), [.url])
        XCTAssertEqual(matches(Self.slack, database([entry(title: "x", url: "https://example.com/slack")])), [])
    }

    // MARK: - Exclusions

    func testDisabledEntriesAndGroupsAreExcluded() {
        let disabledGroup = KPGroup(name: "Off", entries: [entry(title: "Slack")], autoTypeEnabled: .disabled)
        let rows = matches(Self.slack, database([entry(title: "Slack", enabled: false)], groups: [disabledGroup]))

        XCTAssertEqual(rows, [])
    }

    func testExpiredEntriesAreExcluded() {
        var expired = entry(title: "Slack")
        expired.expires = true
        expired.expiryTime = Date(timeIntervalSinceNow: -60)

        XCTAssertEqual(matches(Self.slack, database([expired])), [])
    }

    func testRecycleBinEntriesAreExcluded() {
        let bin = KPGroup(name: "Recycle Bin", entries: [entry(title: "Slack")])

        XCTAssertEqual(matches(Self.slack, database([], groups: [bin], recycleBinUUID: bin.id)), [])
    }

    // MARK: - Search

    func testSearchSkipsMatchedEntriesAndCoversEveryDatabase() {
        let matched = entry(title: "Slack")
        let first = database([matched, entry(title: "Work mail")], name: "Work")
        let second = database([entry(title: "Home mail")], name: "Home")
        let rows = AutoTypeMatcher.matches(for: Self.slack, in: [first, second])

        let found = AutoTypeMatcher.search("mail", in: [first, second], excluding: Set(rows.map(\.entryKey)))
        XCTAssertEqual(found.map(\.title), ["Work mail", "Home mail"])
        XCTAssertEqual(found.map(\.reason), [.search, .search])
        XCTAssertEqual(AutoTypeMatcher.search("slack", in: [first, second], excluding: Set(rows.map(\.entryKey))), [])
    }
}
#endif

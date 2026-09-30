#if os(macOS) && KEEFORGE_AUTO_TYPE
import XCTest
@testable import KeeForge

@MainActor
final class AutoTypePickerViewModelTests: XCTestCase {
    private static let ownPID: pid_t = 100
    private static let slack = AutoTypeTarget(processIdentifier: 200, bundleIdentifier: "com.tinyspeck.slackmacgap", name: "Slack")
    private static let nextPass = AutoTypeTarget(processIdentifier: ownPID, bundleIdentifier: "at.kw.nextpass", name: "NextPass")

    private var frontmost: AutoTypeTarget?
    private var runningPIDs: Set<pid_t> = []
    private var databases: [AutoTypeDatabase] = []
    private var alwaysAsk = true
    private var now = Date(timeIntervalSinceReferenceDate: 0)
    private var unlockRequests = 0
    private var pickerVisibility: [Bool] = []
    private var typed: [(AutoTypeCandidate, AutoTypeTarget)] = []
    private var failures: [AutoTypeFailure] = []
    private var beeps = 0
    private var viewModel: AutoTypePickerViewModel!

    override func setUp() async throws {
        try await super.setUp()
        frontmost = Self.slack
        runningPIDs = [Self.slack.processIdentifier]
        databases = []
        alwaysAsk = true
        now = Date(timeIntervalSinceReferenceDate: 0)
        unlockRequests = 0
        pickerVisibility = []
        typed = []
        failures = []
        beeps = 0
        viewModel = AutoTypePickerViewModel(environment: .init(
            ownProcessIdentifier: Self.ownPID,
            frontmostApplication: { [unowned self] in frontmost },
            isRunning: { [unowned self] in runningPIDs.contains($0.processIdentifier) },
            unlockedDatabases: { [unowned self] in databases },
            alwaysAsk: { [unowned self] in alwaysAsk },
            presentForUnlock: { [unowned self] in unlockRequests += 1 },
            setPickerVisible: { [unowned self] in pickerVisibility.append($0) },
            type: { [unowned self] in typed.append(($0, $1)) },
            presentFailure: { [unowned self] in failures.append($0) },
            beep: { [unowned self] in beeps += 1 },
            now: { [unowned self] in now }
        ))
    }

    override func tearDown() async throws {
        viewModel = nil
        try await super.tearDown()
    }

    private func database(_ name: String, titles: [String]) -> AutoTypeDatabase {
        AutoTypeDatabase(
            id: UUID(),
            name: name,
            root: KPGroup(name: "Root", entries: titles.map { KPEntry(title: $0, username: "alice") })
        )
    }

    func testSearchFiltersAcrossDatabases() {
        databases = [database("Work", titles: ["Slack", "Work mail"]), database("Home", titles: ["Home mail", "Bank"])]

        viewModel.handleHotkey()
        XCTAssertEqual(viewModel.rows.map(\.title), ["Slack"])
        XCTAssertEqual(viewModel.matchRowCount, 1)

        viewModel.query = "mail"
        XCTAssertEqual(viewModel.rows.map(\.title), ["Work mail", "Home mail"])
        XCTAssertEqual(viewModel.rows.map(\.databaseName), ["Work", "Home"])
        XCTAssertEqual(viewModel.matchRowCount, 0)
        XCTAssertEqual(viewModel.selectedIndex, 0)

        viewModel.moveSelection(by: 5)
        XCTAssertEqual(viewModel.selectedIndex, 1)
        viewModel.confirm()
        XCTAssertEqual(typed.map(\.0.title), ["Home mail"])
        XCTAssertEqual(typed.map(\.1), [Self.slack])
        XCTAssertEqual(pickerVisibility, [true, false])
    }

    func testAlwaysAskWithOneMatchShowsThePicker() {
        databases = [database("Work", titles: ["Slack"])]

        viewModel.handleHotkey()

        XCTAssertTrue(viewModel.isPresented)
        XCTAssertEqual(viewModel.target, Self.slack)
        XCTAssertEqual(pickerVisibility, [true])
        XCTAssertTrue(typed.isEmpty)
    }

    func testOneMatchWithoutAlwaysAskTypesDirectly() {
        alwaysAsk = false
        databases = [database("Work", titles: ["Slack", "Bank"])]

        viewModel.handleHotkey()

        XCTAssertFalse(viewModel.isPresented)
        XCTAssertEqual(pickerVisibility, [])
        XCTAssertEqual(typed.map(\.0.title), ["Slack"])
        XCTAssertEqual(typed.map(\.1), [Self.slack])
    }

    func testSeveralMatchesWithoutAlwaysAskShowThePicker() {
        alwaysAsk = false
        databases = [database("Work", titles: ["Slack", "Slack admin"])]

        viewModel.handleHotkey()

        XCTAssertEqual(viewModel.rows.count, 2)
        XCTAssertEqual(pickerVisibility, [true])
    }

    func testZeroMatchesOpensThePickerWithNoRows() {
        alwaysAsk = false
        databases = [database("Work", titles: ["Bank"])]

        viewModel.handleHotkey()

        XCTAssertTrue(viewModel.isPresented)
        XCTAssertEqual(viewModel.rows, [])
        viewModel.confirm()
        XCTAssertTrue(typed.isEmpty)
    }

    func testHotkeyWhileLockedResumesAfterUnlock() {
        viewModel.handleHotkey()

        XCTAssertEqual(unlockRequests, 1)
        XCTAssertTrue(viewModel.hasPendingRequest)
        XCTAssertFalse(viewModel.isPresented)

        // By now NextPass is frontmost; the request keeps the original app.
        frontmost = Self.nextPass
        alwaysAsk = false
        databases = [database("Work", titles: ["Slack"])]
        viewModel.databaseDidUnlock()

        XCTAssertFalse(viewModel.hasPendingRequest)
        XCTAssertEqual(viewModel.target, Self.slack)
        XCTAssertEqual(viewModel.rows.map(\.title), ["Slack"])
        viewModel.confirm()
        XCTAssertEqual(typed.map(\.1), [Self.slack])
    }

    func testCancelledUnlockDropsTheRequest() {
        viewModel.handleHotkey()
        viewModel.unlockDidCancel()

        databases = [database("Work", titles: ["Slack"])]
        viewModel.databaseDidUnlock()

        XCTAssertFalse(viewModel.isPresented)
        XCTAssertEqual(pickerVisibility, [])
    }

    func testStaleRequestIsDroppedOnUnlock() {
        viewModel.handleHotkey()
        now += AutoTypePickerViewModel.pendingLifetime + 1

        databases = [database("Work", titles: ["Slack"])]
        viewModel.databaseDidUnlock()

        XCTAssertFalse(viewModel.isPresented)
    }

    func testHotkeyWithNextPassFrontmostDoesNothing() {
        frontmost = Self.nextPass
        databases = [database("Work", titles: ["NextPass"])]

        viewModel.handleHotkey()

        XCTAssertEqual(beeps, 1)
        XCTAssertFalse(viewModel.isPresented)
        XCTAssertEqual(unlockRequests, 0)
        XCTAssertTrue(typed.isEmpty)
    }

    func testTargetThatQuitWhileThePickerWasOpenIsNotTyped() {
        databases = [database("Work", titles: ["Slack"])]
        viewModel.handleHotkey()
        runningPIDs = []

        viewModel.confirm()

        XCTAssertTrue(typed.isEmpty)
        XCTAssertEqual(failures, [.targetQuit])
        XCTAssertFalse(viewModel.isPresented)
    }

    func testCancelClosesWithoutTyping() {
        databases = [database("Work", titles: ["Slack"])]
        viewModel.handleHotkey()

        viewModel.cancel()

        XCTAssertFalse(viewModel.isPresented)
        XCTAssertEqual(pickerVisibility, [true, false])
        XCTAssertTrue(typed.isEmpty)
    }
}
#endif

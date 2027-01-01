#if os(macOS) && KEEFORGE_AUTO_TYPE
import CryptoKit
import XCTest
@testable import KeeForge

@MainActor
final class AutoTypeCoordinatorTests: XCTestCase {
    private enum Event: Equatable {
        case text(String)
        case key(AutoTypeKey)
        case shortcut(AutoTypeKey, AutoTypeModifiers)
    }

    private final class FakePermission: AutoTypePermissionProviding {
        var isGranted = true
        var requiresManualGrant = false
        func request() -> Bool { isGranted }
        func openSystemSettings() {}
    }

    private final class FakeWorkspace: AutoTypeWorkspace {
        var previousTarget: AutoTypeTarget?
        var frontmostProcessIdentifier: pid_t?
        var handOffs: [AutoTypeTarget] = []
        var broughtForward = 0

        func handOff(to target: AutoTypeTarget) {
            handOffs.append(target)
            frontmostProcessIdentifier = target.processIdentifier
        }

        func bringNextPassForward() {
            broughtForward += 1
        }
    }

    private final class FakePoster: AutoTypeEventPosting {
        var events: [Event] = []
        var afterPost: ((Int) -> Void)?

        func postText(_ character: String, layout: AutoTypeKeyboardLayout) {
            events.append(.text(character))
            afterPost?(events.count)
        }

        func postKey(_ key: AutoTypeKey, modifiers: AutoTypeModifiers, layout: AutoTypeKeyboardLayout) {
            events.append(modifiers.isEmpty ? .key(key) : .shortcut(key, modifiers))
            afterPost?(events.count)
        }
    }

    private static let ownPID: pid_t = 100
    private static let target = AutoTypeTarget(processIdentifier: 200, bundleIdentifier: "com.example.target", name: "Target")

    private let sessionKey = SymmetricKey(size: .bits256)
    private var permission: FakePermission!
    private var workspace: FakeWorkspace!
    private var poster: FakePoster!
    private var secureInput = false
    private var requiresAuthentication = false
    private var authenticationResult = true
    private var authenticationPrompts = 0
    private var failures: [AutoTypeFailure] = []
    private var coordinator: AutoTypeCoordinator!

    override func setUp() async throws {
        try await super.setUp()
        permission = FakePermission()
        workspace = FakeWorkspace()
        workspace.previousTarget = Self.target
        workspace.frontmostProcessIdentifier = Self.ownPID
        poster = FakePoster()
        secureInput = false
        requiresAuthentication = false
        authenticationResult = true
        authenticationPrompts = 0
        failures = []
        coordinator = AutoTypeCoordinator(environment: AutoTypeCoordinator.Environment(
            permission: permission,
            workspace: workspace,
            poster: poster,
            keyboardLayout: { .fakeUS },
            isSecureInputEnabled: { [unowned self] in secureInput },
            requiresAuthentication: { [unowned self] in requiresAuthentication },
            authenticate: { [unowned self] _ in
                authenticationPrompts += 1
                return authenticationResult
            },
            sleep: { _ in try Task.checkCancellation() },
            presentFailure: { [unowned self] in failures.append($0) },
            ownProcessIdentifier: Self.ownPID
        ))
    }

    override func tearDown() async throws {
        coordinator = nil
        poster = nil
        workspace = nil
        permission = nil
        try await super.tearDown()
    }

    private func makeEntry(username: String = "al", password: String = "p1") throws -> KPEntry {
        KPEntry(
            username: username,
            password: password.isEmpty ? .empty : try EncryptedValue.encrypt(password, using: sessionKey)
        )
    }

    private func perform(
        _ entry: KPEntry,
        groupChain: [KPGroup] = [],
        sequence: String? = nil,
        target: AutoTypeTarget? = nil
    ) async {
        let resolver = AutoTypeFieldResolver(
            sessionKey: sessionKey,
            references: FieldReferenceResolver(entries: [entry], sessionKey: sessionKey)
        )
        await coordinator.perform(entry: entry, groupChain: groupChain, sequence: sequence, target: target) { resolver }
    }

    private func makeEntry(sequence: String) throws -> KPEntry {
        var entry = try makeEntry()
        entry.autoType = KPAutoType(defaultSequence: sequence)
        return entry
    }

    private static let fullSequence: [Event] = [.text("a"), .text("l"), .key(.tab), .text("p"), .text("1"), .key(.enter)]

    func testMissingPermissionPostsNothingAndAsksForIt() async throws {
        permission.isGranted = false

        await perform(try makeEntry())

        XCTAssertTrue(coordinator.isShowingPermissionPrompt)
        XCTAssertEqual(poster.events, [])
        XCTAssertEqual(workspace.handOffs, [])
    }

    func testTypesEveryStepInOrderIntoTheTarget() async throws {
        await perform(try makeEntry())

        XCTAssertEqual(workspace.handOffs, [Self.target])
        XCTAssertEqual(poster.events, Self.fullSequence)
        XCTAssertEqual(failures, [])
        XCTAssertFalse(coordinator.isRunning)
    }

    func testComposedCharactersArePostedAsOneEvent() async throws {
        await perform(try makeEntry(username: "", password: "e\u{301}中🔑"))

        XCTAssertEqual(poster.events, [.text("e\u{301}"), .text("中"), .text("🔑"), .key(.enter)])
    }

    func testTargetLosingFocusBeforeTypingStartsAborts() async throws {
        let workspace = self.workspace!
        coordinator = AutoTypeCoordinator(environment: AutoTypeCoordinator.Environment(
            permission: permission,
            workspace: workspace,
            poster: poster,
            keyboardLayout: { .fakeUS },
            isSecureInputEnabled: { false },
            requiresAuthentication: { false },
            authenticate: { _ in true },
            sleep: { _ in
                await MainActor.run { workspace.frontmostProcessIdentifier = 300 }
            },
            presentFailure: { [unowned self] in failures.append($0) },
            ownProcessIdentifier: Self.ownPID
        ))

        await perform(try makeEntry())

        XCTAssertEqual(poster.events, [])
        XCTAssertEqual(failures, [.targetChanged])
        XCTAssertEqual(workspace.broughtForward, 1)
    }

    func testFrontmostAppChangingMidwayStopsTyping() async throws {
        poster.afterPost = { [unowned self] count in
            if count == 2 { workspace.frontmostProcessIdentifier = 300 }
        }

        await perform(try makeEntry())

        XCTAssertEqual(poster.events, [.text("a"), .text("l")])
        XCTAssertEqual(failures, [.targetChanged])
        XCTAssertEqual(workspace.broughtForward, 1)
    }

    func testSecureInputPostsNothing() async throws {
        secureInput = true

        await perform(try makeEntry())

        XCTAssertEqual(poster.events, [])
        XCTAssertEqual(failures, [.secureInputEnabled])
    }

    func testDeniedAuthenticationPostsNothingAndKeepsFocus() async throws {
        requiresAuthentication = true
        authenticationResult = false

        await perform(try makeEntry())

        XCTAssertEqual(authenticationPrompts, 1)
        XCTAssertEqual(workspace.handOffs, [])
        XCTAssertEqual(poster.events, [])
        XCTAssertEqual(failures, [])
    }

    func testAuthenticationOffSkipsThePrompt() async throws {
        requiresAuthentication = false

        await perform(try makeEntry())

        XCTAssertEqual(authenticationPrompts, 0)
        XCTAssertEqual(poster.events, Self.fullSequence)
    }

    func testUsernameOnlyEntrySkipsThePrompt() async throws {
        requiresAuthentication = true

        await perform(try makeEntry(password: ""))

        XCTAssertEqual(authenticationPrompts, 0)
        XCTAssertEqual(poster.events, [.text("a"), .text("l"), .key(.enter)])
    }

    func testLockDuringAuthenticationTypesNothing() async throws {
        requiresAuthentication = true
        let entry = try makeEntry()

        await coordinator.perform(entry: entry, groupChain: []) { nil }

        XCTAssertEqual(authenticationPrompts, 1)
        XCTAssertEqual(workspace.handOffs, [])
        XCTAssertEqual(poster.events, [])
    }

    func testNoPreviousAppIsAnError() async throws {
        workspace.previousTarget = nil

        await perform(try makeEntry())

        XCTAssertEqual(failures, [.noTargetApplication])
        XCTAssertEqual(poster.events, [])
        XCTAssertEqual(workspace.handOffs, [])
    }

    func testPreviousAppBeingNextPassIsAnError() async throws {
        workspace.previousTarget = AutoTypeTarget(processIdentifier: Self.ownPID, bundleIdentifier: "at.kw.nextpass", name: "NextPass")

        await perform(try makeEntry())

        XCTAssertEqual(failures, [.noTargetApplication])
        XCTAssertEqual(poster.events, [])
    }

    func testEmptyEntryReportsNothingToType() async throws {
        await perform(try makeEntry(username: "", password: ""))

        XCTAssertEqual(failures, [.nothingToType])
        XCTAssertFalse(coordinator.isShowingPermissionPrompt)
        XCTAssertEqual(workspace.handOffs, [])
    }

    func testHardLockDuringTypingCancelsPosting() async throws {
        poster.afterPost = { [unowned self] count in
            if count == 3 { coordinator.handleLockTrigger(.screenLocked) }
        }

        await perform(try makeEntry())

        XCTAssertEqual(poster.events, Array(Self.fullSequence.prefix(3)))
        XCTAssertEqual(failures, [])
        XCTAssertEqual(workspace.broughtForward, 0)
        XCTAssertFalse(coordinator.isRunning)
    }

    func testAppDeactivationLockDuringTypingDoesNotCancel() async throws {
        poster.afterPost = { [unowned self] count in
            if count == 3 { coordinator.handleLockTrigger(.appResignedActive) }
        }

        await perform(try makeEntry())

        XCTAssertEqual(poster.events, Self.fullSequence)
        XCTAssertEqual(failures, [])
    }

    func testDisabledEntryReportsDisabledAndPostsNothing() async throws {
        var entry = try makeEntry()
        entry.autoType = KPAutoType(enabled: false)

        await perform(entry)

        XCTAssertEqual(failures, [.disabled])
        XCTAssertEqual(poster.events, [])
        XCTAssertEqual(workspace.handOffs, [])
    }

    func testNearestDisabledGroupDisablesAndNearerEnabledGroupWins() async throws {
        let entry = try makeEntry()

        await perform(entry, groupChain: [KPGroup(name: "Root"), KPGroup(name: "Off", autoTypeEnabled: .disabled)])
        XCTAssertEqual(failures, [.disabled])
        XCTAssertEqual(poster.events, [])

        failures = []
        await perform(entry, groupChain: [
            KPGroup(name: "Off", autoTypeEnabled: .disabled),
            KPGroup(name: "On", autoTypeEnabled: .enabled),
        ])
        XCTAssertEqual(failures, [])
        XCTAssertEqual(poster.events, Self.fullSequence)
    }

    func testParseErrorPostsNothing() async throws {
        requiresAuthentication = true

        await perform(try makeEntry(sequence: "{USERNAME}{TAB}{PASSWORD"))

        XCTAssertEqual(failures, [.invalidSequence(AutoTypeSequenceError(kind: .unmatchedOpeningBrace, position: 15))])
        XCTAssertEqual(authenticationPrompts, 0)
        XCTAssertEqual(poster.events, [])
        XCTAssertEqual(workspace.handOffs, [])
    }

    func testMissingCustomFieldPostsNothingAndSkipsThePrompt() async throws {
        requiresAuthentication = true

        await perform(try makeEntry(sequence: "{PASSWORD}{S:PIN}"))

        XCTAssertEqual(failures, [.missingField("PIN")])
        XCTAssertEqual(authenticationPrompts, 0)
        XCTAssertEqual(poster.events, [])
    }

    func testCustomSequenceTypesKeysShortcutsAndText() async throws {
        await perform(try makeEntry(sequence: "{CLEARFIELD}{USERNAME}{TAB 2}^+x!{ESC}"))

        XCTAssertEqual(poster.events, [
            .shortcut(.character("a"), .command), .key(.backspace), .text("a"), .text("l"),
            .key(.tab), .key(.tab), .shortcut(.character("x"), [.control, .shift]), .text("!"), .key(.escape),
        ])
        XCTAssertEqual(failures, [])
    }

    func testShortcutMissingFromLayoutStopsBeforeTyping() async throws {
        await perform(try makeEntry(sequence: "{USERNAME}#中"))

        XCTAssertEqual(workspace.handOffs, [Self.target])
        XCTAssertEqual(poster.events, [])
        XCTAssertEqual(failures, [.shortcutUnavailable("中")])
        XCTAssertEqual(workspace.broughtForward, 1)
    }

    func testDelaysInTheSequenceAreHonoured() async throws {
        let recorder = DelayRecorder()
        coordinator = AutoTypeCoordinator(environment: AutoTypeCoordinator.Environment(
            permission: permission,
            workspace: workspace,
            poster: poster,
            keyboardLayout: { .fakeUS },
            isSecureInputEnabled: { false },
            requiresAuthentication: { false },
            authenticate: { _ in true },
            sleep: { await recorder.record($0) },
            presentFailure: { _ in },
            ownProcessIdentifier: Self.ownPID
        ))

        await perform(try makeEntry(sequence: "{DELAY=5}x{DELAY 1000}y"))

        let delays = await recorder.delays
        XCTAssertEqual(delays, [
            AutoTypeCoordinator.startDelay, .milliseconds(5), .milliseconds(1000), .milliseconds(5),
        ])
    }

    func testExplicitSequenceReplacesTheEffectiveOne() async throws {
        await perform(try makeEntry(sequence: "{PASSWORD}"), sequence: "{USERNAME}{ENTER}")

        XCTAssertEqual(poster.events, [.text("a"), .text("l"), .key(.enter)])
    }

    func testEmptyExplicitSequenceFallsBackToTheEffectiveOne() async throws {
        await perform(try makeEntry(sequence: "{PASSWORD}"), sequence: "")

        XCTAssertEqual(poster.events, [.text("p"), .text("1")])
    }

    func testExplicitTargetWinsOverThePreviousApp() async throws {
        let hotkeyTarget = AutoTypeTarget(processIdentifier: 300, bundleIdentifier: "com.example.remote", name: "Remote")

        await perform(try makeEntry(), target: hotkeyTarget)

        XCTAssertEqual(workspace.handOffs, [hotkeyTarget])
        XCTAssertEqual(poster.events, Self.fullSequence)
    }

    func testExplicitTargetBeingNextPassIsAnError() async throws {
        let ownApp = AutoTypeTarget(processIdentifier: Self.ownPID, bundleIdentifier: "at.kw.nextpass", name: "NextPass")

        await perform(try makeEntry(), target: ownApp)

        XCTAssertEqual(failures, [.noTargetApplication])
        XCTAssertEqual(poster.events, [])
    }

    func testMissingPermissionBringsNextPassForwardForThePrompt() async throws {
        permission.isGranted = false

        await perform(try makeEntry(), target: Self.target)

        XCTAssertTrue(coordinator.isShowingPermissionPrompt)
        XCTAssertEqual(workspace.broughtForward, 1)
    }

    func testTimingUsesStartDelayThenKeyDelay() async throws {
        let recorder = DelayRecorder()
        coordinator = AutoTypeCoordinator(environment: AutoTypeCoordinator.Environment(
            permission: permission,
            workspace: workspace,
            poster: poster,
            keyboardLayout: { .fakeUS },
            isSecureInputEnabled: { false },
            requiresAuthentication: { false },
            authenticate: { _ in true },
            sleep: { await recorder.record($0) },
            presentFailure: { _ in },
            ownProcessIdentifier: Self.ownPID
        ))

        await perform(try makeEntry(username: "", password: "x"))

        let delays = await recorder.delays
        XCTAssertEqual(delays, [AutoTypeCoordinator.startDelay, .milliseconds(25), .milliseconds(25)])
    }
}

private actor DelayRecorder {
    private(set) var delays: [Duration] = []

    func record(_ duration: Duration) {
        delays.append(duration)
    }
}
#endif

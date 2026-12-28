import XCTest
@testable import KeeForge

@MainActor
final class SecretAccessGateTests: XCTestCase {
    private var period = SettingsService.AuthenticationGracePeriod.alwaysAsk
    private var instant = ContinuousClock.now
    private var isAuthenticationAvailable = true
    private var promptError: Error?
    private var promptCount = 0
    private var duringPrompt: (() -> Void)?

    private func makeGate() -> SecretAccessGate {
        SecretAccessGate(
            gracePeriod: { self.period },
            now: { self.instant },
            isAuthenticationAvailable: { self.isAuthenticationAvailable },
            prompt: { _ in
                self.promptCount += 1
                self.duringPrompt?()
                if let error = self.promptError { throw error }
            }
        )
    }

    func testAlwaysAskRequiresAuthenticationRightAfterOne() async throws {
        let gate = makeGate()

        XCTAssertTrue(gate.requiresAuthentication)
        try await gate.authenticate(reason: "test")

        XCTAssertEqual(promptCount, 1)
        XCTAssertTrue(gate.requiresAuthentication)
    }

    func testATimedPeriodSkipsThePromptUntilItRunsOut() async throws {
        period = .thirtySeconds
        let gate = makeGate()
        try await gate.authenticate(reason: "test")

        instant += .seconds(29)
        XCTAssertFalse(gate.requiresAuthentication)
        instant += .seconds(1)
        XCTAssertTrue(gate.requiresAuthentication)
    }

    func testNeverAskLastsUntilTheSessionEndsIt() {
        period = .never
        let gate = makeGate()
        gate.noteSuccessfulAuthentication()

        instant += .seconds(24 * 60 * 60)
        XCTAssertFalse(gate.requiresAuthentication)

        gate.invalidate()
        XCTAssertTrue(gate.requiresAuthentication)
    }

    func testAFailedPromptEndsTheGracePeriod() async {
        period = .fiveMinutes
        let gate = makeGate()
        gate.noteSuccessfulAuthentication()
        promptError = CancellationError()

        do {
            try await gate.authenticate(reason: "test")
            XCTFail("A failed prompt must throw")
        } catch {}

        XCTAssertTrue(gate.requiresAuthentication)
    }

    func testAnInvalidationDuringThePromptGrantsNothing() async {
        period = .fiveMinutes
        let gate = makeGate()
        duringPrompt = { gate.invalidate() }

        do {
            try await gate.authenticate(reason: "test")
            XCTFail("A session invalidated behind the prompt must not be granted")
        } catch {}

        XCTAssertTrue(gate.requiresAuthentication)
    }

    func testAShorterSettingCapsTheGrantForGood() {
        period = .fiveMinutes
        let gate = makeGate()
        gate.noteSuccessfulAuthentication()
        instant += .seconds(40)

        period = .thirtySeconds
        XCTAssertTrue(gate.requiresAuthentication)
        period = .fiveMinutes
        XCTAssertTrue(gate.requiresAuthentication, "Selecting the old period again must not bring the grant back")
    }

    func testAlwaysAskRevokesTheGrantWhenTheSettingIsAnnounced() {
        period = .never
        let gate = makeGate()
        gate.noteSuccessfulAuthentication()

        period = .alwaysAsk
        SecretAccessGate.gracePeriodSettingDidChange()
        period = .never

        XCTAssertTrue(gate.requiresAuthentication)
    }

    func testALongerSettingTakesANewAuthentication() {
        period = .thirtySeconds
        let gate = makeGate()
        gate.noteSuccessfulAuthentication()

        period = .never
        instant += .seconds(40)
        XCTAssertTrue(gate.requiresAuthentication)

        gate.noteSuccessfulAuthentication()
        instant += .seconds(3_600)
        XCTAssertFalse(gate.requiresAuthentication)
    }

    func testAnUnlockInvalidatedWhileItRanGrantsNothing() {
        period = .fiveMinutes
        let gate = makeGate()

        let interrupted = gate.beginAuthentication()
        gate.invalidate()
        gate.noteSuccessfulAuthentication(since: interrupted)
        XCTAssertTrue(gate.requiresAuthentication)

        let undisturbed = gate.beginAuthentication()
        gate.noteSuccessfulAuthentication(since: undisturbed)
        XCTAssertFalse(gate.requiresAuthentication)
    }

    func testADeviceWithoutProtectionNeverRequiresAuthentication() {
        isAuthenticationAvailable = false
        XCTAssertFalse(makeGate().requiresAuthentication)
    }

    func testTheSettingDefaultsToAlwaysAskAndReadsAnUnknownValueAsAlwaysAsk() {
        let key = "KeeForge.authenticationGracePeriod"
        defer { AppDefaults.standard.removeObject(forKey: key) }

        AppDefaults.standard.removeObject(forKey: key)
        XCTAssertEqual(SettingsService.authenticationGracePeriod, .alwaysAsk)
        AppDefaults.standard.set("forever", forKey: key)
        XCTAssertEqual(SettingsService.authenticationGracePeriod, .alwaysAsk)
        SettingsService.authenticationGracePeriod = .oneMinute
        XCTAssertEqual(SettingsService.authenticationGracePeriod, .oneMinute)
    }
}

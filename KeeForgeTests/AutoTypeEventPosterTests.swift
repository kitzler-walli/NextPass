#if os(macOS) && KEEFORGE_AUTO_TYPE
import Carbon.HIToolbox
import XCTest
@testable import KeeForge

@MainActor
final class AutoTypeEventPosterTests: XCTestCase {
    private var sent: [AutoTypeKeyEvent] = []
    private var failOn: ((AutoTypeKeyEvent) -> Bool)?

    private struct SendFailed: Error {}

    private func makePoster() -> CGEventAutoTypePoster {
        CGEventAutoTypePoster { [unowned self] event in
            if failOn?(event) == true { throw SendFailed() }
            sent.append(event)
        }
    }

    private static let shift = CGKeyCode(kVK_Shift)
    private static let control = CGKeyCode(kVK_Control)
    private static let keyA = CGKeyCode(kVK_ANSI_A)

    func testUnmodifiedTextIsJustTheKey() {
        makePoster().postText("a", layout: .fakeUS)

        XCTAssertEqual(sent, [
            AutoTypeKeyEvent(keyCode: Self.keyA, keyDown: true, flags: [], text: "a"),
            AutoTypeKeyEvent(keyCode: Self.keyA, keyDown: false, flags: [], text: "a"),
        ])
    }

    func testShiftedTextPressesAndReleasesShiftAroundTheKey() {
        makePoster().postText("A", layout: .fakeUS)

        XCTAssertEqual(sent, [
            AutoTypeKeyEvent(keyCode: Self.shift, keyDown: true, flags: .shift, isModifier: true),
            AutoTypeKeyEvent(keyCode: Self.keyA, keyDown: true, flags: .shift, text: "A"),
            AutoTypeKeyEvent(keyCode: Self.keyA, keyDown: false, flags: .shift, text: "A"),
            AutoTypeKeyEvent(keyCode: Self.shift, keyDown: false, flags: [], isModifier: true),
        ])
    }

    func testShortcutReleasesModifiersInReverseOrder() {
        makePoster().postKey(.character("a"), modifiers: [.control, .shift], layout: .fakeUS)

        XCTAssertEqual(sent, [
            AutoTypeKeyEvent(keyCode: Self.control, keyDown: true, flags: .control, isModifier: true),
            AutoTypeKeyEvent(keyCode: Self.shift, keyDown: true, flags: [.control, .shift], isModifier: true),
            AutoTypeKeyEvent(keyCode: Self.keyA, keyDown: true, flags: [.control, .shift]),
            AutoTypeKeyEvent(keyCode: Self.keyA, keyDown: false, flags: [.control, .shift]),
            AutoTypeKeyEvent(keyCode: Self.shift, keyDown: false, flags: .control, isModifier: true),
            AutoTypeKeyEvent(keyCode: Self.control, keyDown: false, flags: [], isModifier: true),
        ])
    }

    func testControlAIsControlThenA() {
        makePoster().postKey(.character("a"), modifiers: .control, layout: .fakeUS)

        XCTAssertEqual(sent.map(\.keyCode), [Self.control, Self.keyA, Self.keyA, Self.control])
        XCTAssertEqual(sent.map(\.keyDown), [true, true, false, false])
    }

    func testFailureBetweenModifierDownAndKeyStillReleasesModifiers() {
        failOn = { $0.keyCode == Self.keyA && $0.keyDown }

        makePoster().postKey(.character("a"), modifiers: [.control, .shift], layout: .fakeUS)

        XCTAssertEqual(sent, [
            AutoTypeKeyEvent(keyCode: Self.control, keyDown: true, flags: .control, isModifier: true),
            AutoTypeKeyEvent(keyCode: Self.shift, keyDown: true, flags: [.control, .shift], isModifier: true),
            AutoTypeKeyEvent(keyCode: Self.shift, keyDown: false, flags: .control, isModifier: true),
            AutoTypeKeyEvent(keyCode: Self.control, keyDown: false, flags: [], isModifier: true),
        ])
    }

    func testFailurePressingASecondModifierReleasesBoth() {
        failOn = { $0.keyCode == Self.shift && $0.keyDown }

        makePoster().postKey(.character("a"), modifiers: [.control, .shift], layout: .fakeUS)

        XCTAssertEqual(sent.filter { $0.keyDown == false }.map(\.keyCode), [Self.shift, Self.control])
        XCTAssertFalse(sent.contains { $0.keyCode == Self.keyA })
    }
}
#endif

#if os(macOS) && KEEFORGE_AUTO_TYPE
import Carbon.HIToolbox
import XCTest
@testable import KeeForge

extension AutoTypeKeyboardLayout {
    /// A slice of the US layout: letters, digits, space, and a few symbols.
    static let fakeUS = AutoTypeKeyboardLayout(rows: [
        (kVK_ANSI_A, "a", "A", "å"), (kVK_ANSI_V, "v", "V", "√"), (kVK_ANSI_X, "x", "X", "≈"),
        (kVK_ANSI_Y, "y", "Y", "¥"), (kVK_ANSI_Z, "z", "Z", "Ω"), (kVK_ANSI_L, "l", "L", "¬"),
        (kVK_ANSI_P, "p", "P", "π"), (kVK_ANSI_1, "1", "!", "¡"), (kVK_ANSI_Equal, "=", "+", "≠"),
        (kVK_Space, " ", " ", " "),
    ])

    /// A slice of German QWERTZ, where Y and Z swap places.
    static let fakeGerman = AutoTypeKeyboardLayout(rows: [
        (kVK_ANSI_A, "a", "A", "å"), (kVK_ANSI_Y, "z", "Z", "Ω"), (kVK_ANSI_Z, "y", "Y", "¥"),
    ])

    init(rows: [(Int, String, String, String)]) {
        self.init { keyCode, modifiers in
            guard let row = rows.first(where: { $0.0 == Int(keyCode) }) else { return nil }
            switch modifiers {
            case []: return row.1
            case .shift: return row.2
            case .option: return row.3
            default: return nil
            }
        }
    }
}

final class AutoTypeKeyboardLayoutTests: XCTestCase {
    func testTextUsesTheLayoutKeyAndKeepsTheUnicodeString() {
        let layout = AutoTypeKeyboardLayout.fakeUS

        XCTAssertEqual(layout.keystroke(forText: "a"), AutoTypeKeystroke(keyCode: CGKeyCode(kVK_ANSI_A), modifiers: [], text: "a"))
        XCTAssertEqual(layout.keystroke(forText: "A"), AutoTypeKeystroke(keyCode: CGKeyCode(kVK_ANSI_A), modifiers: .shift, text: "A"))
        XCTAssertEqual(layout.keystroke(forText: "!"), AutoTypeKeystroke(keyCode: CGKeyCode(kVK_ANSI_1), modifiers: .shift, text: "!"))
        XCTAssertEqual(layout.keystroke(forText: "å"), AutoTypeKeystroke(keyCode: CGKeyCode(kVK_ANSI_A), modifiers: .option, text: "å"))
    }

    func testCharactersOffTheLayoutFallBackToUnicodeOnKeycodeZero() {
        let layout = AutoTypeKeyboardLayout.fakeUS

        for text in ["中", "🔑", "e\u{301}"] {
            XCTAssertEqual(layout.keystroke(forText: text), AutoTypeKeystroke(keyCode: 0, modifiers: [], text: text), text)
        }
    }

    func testPlainestModifierCombinationWins() {
        // The fake US space key types a space with every modifier; no modifier wins.
        XCTAssertEqual(AutoTypeKeyboardLayout.fakeUS.keystroke(forText: " ").modifiers, [])
    }

    func testShortcutsPressTheKeyThatTypesTheCharacter() {
        XCTAssertEqual(
            AutoTypeKeyboardLayout.fakeUS.keystroke(for: .character("z"), modifiers: .command),
            AutoTypeKeystroke(keyCode: CGKeyCode(kVK_ANSI_Z), modifiers: .command, text: nil)
        )
        XCTAssertEqual(
            AutoTypeKeyboardLayout.fakeGerman.keystroke(for: .character("z"), modifiers: .command),
            AutoTypeKeystroke(keyCode: CGKeyCode(kVK_ANSI_Y), modifiers: .command, text: nil)
        )
        XCTAssertEqual(
            AutoTypeKeyboardLayout.fakeUS.keystroke(for: .character("+"), modifiers: .control),
            AutoTypeKeystroke(keyCode: CGKeyCode(kVK_ANSI_Equal), modifiers: [.control, .shift], text: nil)
        )
        XCTAssertNil(AutoTypeKeyboardLayout.fakeUS.keystroke(for: .character("中"), modifiers: .command))
    }

    func testNamedKeysUseFixedKeycodes() {
        let layout = AutoTypeKeyboardLayout.fakeGerman

        XCTAssertEqual(layout.keystroke(for: .tab, modifiers: .shift), AutoTypeKeystroke(keyCode: CGKeyCode(kVK_Tab), modifiers: .shift, text: nil))
        XCTAssertEqual(layout.keystroke(for: .function(16), modifiers: [])?.keyCode, CGKeyCode(kVK_F16))
        XCTAssertEqual(layout.keystroke(for: .insert, modifiers: [])?.keyCode, CGKeyCode(kVK_Help))
    }

    func testPlanReportsShortcutsTheLayoutCannotPress() {
        let plan = AutoTypePlan(steps: [.text("中"), .key(.character("a"), modifiers: .command), .key(.character("ß"), modifiers: .control)])

        XCTAssertEqual(plan.firstUnavailableShortcut(in: .fakeUS), "ß")
    }

    // MARK: - Live layouts

    @MainActor
    func testCurrentLayoutMapsAToANSIAWhenTheHostIsUS() throws {
        let source = try XCTUnwrap(TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue())
        let sourceID = TISGetInputSourceProperty(source, kTISPropertyInputSourceID)
            .map { Unmanaged<CFString>.fromOpaque($0).takeUnretainedValue() as String }
        guard sourceID == "com.apple.keylayout.US" else {
            throw XCTSkip("The host keyboard layout is \(sourceID ?? "unknown"), not US.")
        }

        let layout = AutoTypeKeyboardLayout.current()

        XCTAssertEqual(layout.keystroke(forText: "a"), AutoTypeKeystroke(keyCode: CGKeyCode(kVK_ANSI_A), modifiers: [], text: "a"))
        XCTAssertEqual(layout.keystroke(forText: "A").modifiers, .shift)
    }

    @MainActor
    func testInstalledGermanLayoutPressesYForZ() throws {
        let layout = try installedLayout("com.apple.keylayout.German")

        XCTAssertEqual(layout.keystroke(for: .character("z"), modifiers: .command)?.keyCode, CGKeyCode(kVK_ANSI_Y))
        XCTAssertEqual(layout.keystroke(forText: "ö").keyCode, CGKeyCode(kVK_ANSI_Semicolon))
    }

    @MainActor
    func testInstalledUSLayoutMapsAToANSIA() throws {
        let layout = try installedLayout("com.apple.keylayout.US")

        XCTAssertEqual(layout.keystroke(forText: "a").keyCode, CGKeyCode(kVK_ANSI_A))
        XCTAssertEqual(layout.keystroke(forText: "@"), AutoTypeKeystroke(keyCode: CGKeyCode(kVK_ANSI_2), modifiers: .shift, text: "@"))
    }

    /// Reads an installed layout without switching the input source.
    @MainActor
    private func installedLayout(_ sourceID: String) throws -> AutoTypeKeyboardLayout {
        let filter = [kTISPropertyInputSourceID as String: sourceID] as CFDictionary
        guard let sources = TISCreateInputSourceList(filter, true)?.takeRetainedValue() as? [TISInputSource],
              let source = sources.first,
              let layout = AutoTypeKeyboardLayout(inputSource: source)
        else { throw XCTSkip("\(sourceID) is not installed.") }
        return layout
    }
}
#endif

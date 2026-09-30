#if os(macOS) && KEEFORGE_AUTO_TYPE
import XCTest
@testable import KeeForge

final class AutoTypeSequenceParserTests: XCTestCase {
    private func tokens(_ source: String) throws -> [AutoTypeToken] {
        try AutoTypeSequenceParser.parse(source).tokens
    }

    private func assertError(
        _ source: String,
        _ kind: AutoTypeSequenceError.Kind,
        at position: Int,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        XCTAssertThrowsError(try AutoTypeSequenceParser.parse(source), file: file, line: line) { error in
            XCTAssertEqual(error as? AutoTypeSequenceError, AutoTypeSequenceError(kind: kind, position: position), file: file, line: line)
        }
    }

    func testEveryFieldPlaceholderParses() throws {
        let expected: [String: AutoTypeField] = [
            "USERNAME": .username, "PASSWORD": .password, "TITLE": .title,
            "URL": .url, "NOTES": .notes, "TOTP": .totp, "S:My Field": .custom("My Field"),
        ]
        for (placeholder, field) in expected {
            XCTAssertEqual(try tokens("{\(placeholder)}"), [.field(field)], placeholder)
        }
    }

    func testEveryKeyParses() throws {
        let expected: [String: AutoTypeKey] = [
            "TAB": .tab, "ENTER": .enter, "SPACE": .space, "BS": .backspace, "BACKSPACE": .backspace,
            "BKSP": .backspace, "DEL": .delete, "DELETE": .delete, "INS": .insert, "INSERT": .insert,
            "ESC": .escape, "UP": .up, "DOWN": .down, "LEFT": .left, "RIGHT": .right,
            "HOME": .home, "END": .end, "PGUP": .pageUp, "PGDN": .pageDown,
        ]
        for (placeholder, key) in expected {
            XCTAssertEqual(try tokens("{\(placeholder)}"), [.key(key)], placeholder)
        }
        for number in 1...16 {
            XCTAssertEqual(try tokens("{F\(number)}"), [.key(.function(number))])
        }
        assertError("{F17}", .unknownPlaceholder("F17"), at: 0)
    }

    func testPlaceholdersAreCaseInsensitive() throws {
        XCTAssertEqual(try tokens("{username}{Tab}{pAsSwOrD}{enter}"), [
            .field(.username), .key(.tab), .field(.password), .key(.enter),
        ])
        XCTAssertEqual(try tokens("{s:Field}"), [.field(.custom("Field"))])
    }

    func testCustomFieldKeepsSpacesAndCase() throws {
        XCTAssertEqual(try tokens("{S:My Field}"), [.field(.custom("My Field"))])
        XCTAssertEqual(try tokens("{S: padded }"), [.field(.custom(" padded "))])
    }

    func testRepeats() throws {
        XCTAssertEqual(try tokens("{TAB 3}"), Array(repeating: .key(.tab), count: 3))
        XCTAssertEqual(try tokens("{enter 2}"), [.key(.enter), .key(.enter)])
        XCTAssertEqual(try tokens("{TAB 0}"), [])
        XCTAssertEqual(try tokens("{TAB 100}").count, 100)
        assertError("{TAB 101}", .invalidValue("TAB 101"), at: 0)
        assertError("x{TAB -1}", .invalidValue("TAB -1"), at: 1)
        assertError("{TAB x}", .invalidValue("TAB x"), at: 0)
    }

    func testDelays() throws {
        XCTAssertEqual(try tokens("{DELAY 500}"), [.delay(.milliseconds(500))])
        XCTAssertEqual(try tokens("{DELAY=50}"), [.setKeyDelay(.milliseconds(50))])
        XCTAssertEqual(try tokens("{delay 10000}{delay=500}"), [.delay(.milliseconds(10_000)), .setKeyDelay(.milliseconds(500))])
        assertError("{DELAY 10001}", .invalidValue("DELAY 10001"), at: 0)
        assertError("{DELAY=501}", .invalidValue("DELAY=501"), at: 0)
        assertError("{DELAY}", .unknownPlaceholder("DELAY"), at: 0)
    }

    func testModifiersApplyToExactlyTheNextToken() throws {
        XCTAssertEqual(try tokens("^ab"), [.key(.character("a"), modifiers: .control), .text("b")])
        XCTAssertEqual(try tokens("#v"), [.key(.character("v"), modifiers: .command)])
        XCTAssertEqual(try tokens("%x+y"), [
            .key(.character("x"), modifiers: .option), .key(.character("y"), modifiers: .shift),
        ])
        XCTAssertEqual(try tokens("^+a"), [.key(.character("a"), modifiers: [.control, .shift])])
        XCTAssertEqual(try tokens("+{TAB}{TAB}"), [.key(.tab, modifiers: .shift), .key(.tab)])
        XCTAssertEqual(try tokens("+{TAB 2}"), [.key(.tab, modifiers: .shift), .key(.tab, modifiers: .shift)])
        XCTAssertEqual(try tokens("^{+}"), [.key(.character("+"), modifiers: .control)])
    }

    func testTildeIsEnter() throws {
        XCTAssertEqual(try tokens("a~"), [.text("a"), .key(.enter)])
        XCTAssertEqual(try tokens("+~"), [.key(.enter, modifiers: .shift)])
    }

    func testModifierWithoutAKeyIsAnError() {
        assertError("ab^", .danglingModifier, at: 2)
        assertError("x+^{USERNAME}", .danglingModifier, at: 1)
        assertError("#{DELAY 5}", .danglingModifier, at: 0)
        assertError("%{CLEARFIELD}", .danglingModifier, at: 0)
    }

    func testLiteralEscapes() throws {
        for literal in ["+", "^", "%", "~", "#", "(", ")", "[", "]", "{", "}"] {
            XCTAssertEqual(try tokens("{\(literal)}"), [.text(literal)], literal)
        }
        XCTAssertEqual(try tokens("a{+}b{}}c"), [.text("a+b}c")])
    }

    func testPlainTextIsLiteral() throws {
        XCTAssertEqual(try tokens("Hello, wörld (1) [2] 🔑"), [.text("Hello, wörld (1) [2] 🔑")])
        XCTAssertEqual(try tokens(""), [])
    }

    func testClearField() throws {
        XCTAssertEqual(try tokens("{CLEARFIELD}"), [.key(.character("a"), modifiers: .command), .key(.backspace)])
    }

    func testDefaultSequenceRoundTripsThroughTheParser() throws {
        XCTAssertEqual(try tokens("{USERNAME}{TAB}{PASSWORD}{ENTER}"), [
            .field(.username), .key(.tab), .field(.password), .key(.enter),
        ])
    }

    func testBraceErrorsReportTheirPosition() {
        assertError("{USERNAME", .unmatchedOpeningBrace, at: 0)
        assertError("{TAB}{PASSWORD", .unmatchedOpeningBrace, at: 5)
        assertError("ab}", .unmatchedClosingBrace, at: 2)
        assertError("{}", .unknownPlaceholder(""), at: 0)
    }

    func testUnknownAndUnsupportedPlaceholders() {
        assertError("x{FOO}", .unknownPlaceholder("FOO"), at: 1)
        assertError("{USERNAME 2}", .unknownPlaceholder("USERNAME 2"), at: 0)
        assertError("{S:}", .unknownPlaceholder("S:"), at: 0)
        for placeholder in [
            "PICKCHARS", "PICKCHARS:Password:C=3", "T-CONV:/x/u/", "T-REPLACE-RX:/a/b/c/",
            "APPACTIVATE Notepad", "BEEP 800 200", "VKEY 13", "VKEY-NX 13", "C:comment", "MODE=VIRTUAL",
        ] {
            assertError("ab{\(placeholder)}", .unsupportedPlaceholder(placeholder), at: 2)
        }
    }

    func testErrorMessagesAreOneBased() {
        let error = AutoTypeSequenceError(kind: .unknownPlaceholder("FOO"), position: 1)
        XCTAssertTrue(error.message.contains("2"), error.message)
        XCTAssertTrue(error.message.contains("{FOO}"), error.message)
    }
}
#endif

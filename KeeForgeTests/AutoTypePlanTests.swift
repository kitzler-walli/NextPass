#if os(macOS) && KEEFORGE_AUTO_TYPE
import CryptoKit
import XCTest
@testable import KeeForge

final class AutoTypePlanTests: XCTestCase {
    private let sessionKey = SymmetricKey(size: .bits256)

    private func makeEntry(username: String = "", password: String = "") throws -> KPEntry {
        KPEntry(
            title: "Login",
            username: username,
            password: password.isEmpty ? .empty : try EncryptedValue.encrypt(password, using: sessionKey)
        )
    }

    private func resolver(for entries: [KPEntry]) -> AutoTypeFieldResolver {
        AutoTypeFieldResolver(
            sessionKey: sessionKey,
            references: FieldReferenceResolver(entries: entries, sessionKey: sessionKey)
        )
    }

    private func plan(for entry: KPEntry, alongside others: [KPEntry] = []) -> AutoTypePlan {
        (try? resolver(for: [entry] + others).plan(for: .defaultSequence(for: entry), entry: entry)) ?? AutoTypePlan(steps: [])
    }

    private func plan(_ source: String, for entry: KPEntry, date: Date = Date()) throws -> AutoTypePlan {
        try resolver(for: [entry]).plan(for: AutoTypeSequenceParser.parse(source), entry: entry, date: date)
    }

    func testFullEntryTypesUsernameTabPasswordEnter() throws {
        let entry = try makeEntry(username: "alice", password: "hunter2")

        XCTAssertEqual(plan(for: entry).steps, [
            .text("alice"), .key(.tab, modifiers: []), .text("hunter2"), .key(.enter, modifiers: []),
        ])
        XCTAssertTrue(AutoTypeSequence.defaultSequence(for: entry).requiresAuthentication(for: entry))
    }

    func testEmptyUsernameTypesPasswordEnter() throws {
        let entry = try makeEntry(password: "hunter2")

        XCTAssertEqual(plan(for: entry).steps, [.text("hunter2"), .key(.enter, modifiers: [])])
    }

    func testEmptyPasswordTypesUsernameEnterWithoutAuthentication() throws {
        let entry = try makeEntry(username: "alice")

        XCTAssertEqual(plan(for: entry).steps, [.text("alice"), .key(.enter, modifiers: [])])
        XCTAssertFalse(AutoTypeSequence.defaultSequence(for: entry).requiresAuthentication(for: entry))
    }

    func testEmptyEntryHasNothingToType() throws {
        let entry = try makeEntry()

        XCTAssertTrue(AutoTypeSequence.defaultSequence(for: entry).isEmpty)
        XCTAssertEqual(plan(for: entry).steps, [])
        XCTAssertFalse(plan(for: entry).typesAnything)
    }

    func testPasswordReferenceResolvesToTheReferencedValue() throws {
        let targetID = try XCTUnwrap(UUID(uuidString: "46C9B1FF-BD4A-BC4B-BB26-0BA1AB0A2E9F"))
        let target = KPEntry(
            id: targetID,
            title: "Shared",
            username: "shared-user",
            password: try EncryptedValue.encrypt("shared-secret", using: sessionKey)
        )
        let entry = try makeEntry(
            username: "{REF:U@I:46C9B1FFBD4ABC4BBB260BA1AB0A2E9F}",
            password: "{REF:P@I:46C9B1FFBD4ABC4BBB260BA1AB0A2E9F}"
        )

        XCTAssertEqual(plan(for: entry, alongside: [target]).steps, [
            .text("shared-user"), .key(.tab, modifiers: []), .text("shared-secret"), .key(.enter, modifiers: []),
        ])
    }

    func testNonASCIIPasswordsSurviveExactly() throws {
        for password in ["pässwörd", "straße", "中文密码", "🔑🐙👩‍👩‍👧", "e\u{301}clair"] {
            let entry = try makeEntry(password: password)
            XCTAssertEqual(plan(for: entry).steps.first, .text(password), password)
        }
    }

    func testUndecryptablePasswordTypesNothingForIt() throws {
        let entry = KPEntry(
            username: "alice",
            password: try EncryptedValue.encrypt("hunter2", using: SymmetricKey(size: .bits256))
        )

        XCTAssertEqual(plan(for: entry).steps, [
            .text("alice"), .key(.tab, modifiers: []), .key(.enter, modifiers: []),
        ])
    }

    // MARK: - Effective sequence

    private func entry(sequence: String?) throws -> KPEntry {
        var entry = try makeEntry(username: "alice", password: "hunter2")
        entry.autoType = sequence.map { KPAutoType(defaultSequence: $0) }
        return entry
    }

    func testEntrySequenceOverridesGroupSequence() throws {
        let entry = try entry(sequence: "{PASSWORD}")
        let chain = [KPGroup(name: "Root", defaultAutoTypeSequence: "{USERNAME}")]

        XCTAssertEqual(try AutoTypeSequence.effective(for: entry, groupChain: chain).tokens, [.field(.password)])
    }

    func testNearestGroupOverridesRoot() throws {
        let entry = try entry(sequence: nil)
        let chain = [
            KPGroup(name: "Root", defaultAutoTypeSequence: "{USERNAME}"),
            KPGroup(name: "Middle", defaultAutoTypeSequence: "{TITLE}"),
            KPGroup(name: "Leaf", defaultAutoTypeSequence: ""),
        ]

        XCTAssertEqual(try AutoTypeSequence.effective(for: entry, groupChain: chain).tokens, [.field(.title)])
    }

    func testNoSequenceAnywhereUsesShrinkingDefault() throws {
        var entry = try makeEntry(password: "hunter2")
        entry.autoType = KPAutoType(defaultSequence: "")
        let chain = [KPGroup(name: "Root"), KPGroup(name: "Leaf")]

        XCTAssertEqual(
            try AutoTypeSequence.effective(for: entry, groupChain: chain),
            AutoTypeSequence.defaultSequence(for: entry)
        )
        XCTAssertEqual(AutoTypeSequence.defaultSequence(for: entry).tokens, [.field(.password), .key(.enter)])
    }

    func testInvalidEffectiveSequenceThrows() throws {
        let entry = try entry(sequence: "{USERNAME}{PICKCHARS}")

        XCTAssertThrowsError(try AutoTypeSequence.effective(for: entry, groupChain: [])) { error in
            XCTAssertEqual(error as? AutoTypeSequenceError, AutoTypeSequenceError(kind: .unsupportedPlaceholder("PICKCHARS"), position: 10))
        }
    }

    // MARK: - Menu

    func testMenuLeadsWithTheEffectiveSequenceThenSingleFields() throws {
        var entry = try makeEntry(username: "ada", password: "hunter2")
        entry.url = "https://example.com"
        entry.autoType = KPAutoType(defaultSequence: "{PASSWORD}{TAB}{USERNAME}")

        let menu = entry.autoTypeMenu(groupChain: [KPGroup(name: "Root")])

        XCTAssertEqual(menu.effective.title, "{PASSWORD}{TAB}{USERNAME}")
        XCTAssertNil(menu.effective.sequence)
        XCTAssertTrue(menu.effective.isEnabled)
        XCTAssertEqual(
            menu.fields.map(\.sequence),
            ["{USERNAME}", "{USERNAME}{ENTER}", "{PASSWORD}", "{PASSWORD}{ENTER}", "{URL}", "{URL}{ENTER}"]
        )
        XCTAssertEqual(
            menu.fields.map(\.id),
            ["username", "username-enter", "password", "password-enter", "url", "url-enter"]
        )
        XCTAssertTrue(menu.fields.allSatisfy(\.isEnabled))
    }

    func testMenuDisablesItemsForEmptyFields() throws {
        let entry = try makeEntry(password: "hunter2")

        let menu = entry.autoTypeMenu(groupChain: [KPGroup(name: "Root")])

        XCTAssertEqual(menu.effective.title, "{PASSWORD}{ENTER}")
        XCTAssertEqual(menu.fields.filter(\.isEnabled).map(\.id), ["password", "password-enter"])
    }

    func testMenuOffersTheVerificationCodeOnlyWhenTheEntryHasOne() throws {
        var entry = try makeEntry(username: "ada")
        XCTAssertFalse(entry.autoTypeMenu(groupChain: []).fields.contains { $0.id == "totp" })

        entry.totpConfig = TOTPConfig(secret: try EncryptedValue.encrypt("GEZDGNBVGY3TQOJQ", using: sessionKey))
        let ids = entry.autoTypeMenu(groupChain: []).fields.map(\.id)
        XCTAssertEqual(ids, ["username", "username-enter", "password", "password-enter", "totp", "url", "url-enter"])
    }

    func testMenuForAnEmptyEntryHasNothingEnabled() throws {
        let menu = try makeEntry().autoTypeMenu(groupChain: [KPGroup(name: "Root")])

        XCTAssertEqual(menu.effective.title, "{USERNAME}{TAB}{PASSWORD}{ENTER}")
        XCTAssertFalse(menu.effective.isEnabled)
        XCTAssertFalse(menu.fields.contains(where: \.isEnabled))
    }

    func testMenuItemsParse() throws {
        var entry = try makeEntry(username: "ada", password: "hunter2")
        entry.totpConfig = TOTPConfig(secret: try EncryptedValue.encrypt("GEZDGNBVGY3TQOJQ", using: sessionKey))
        for item in entry.autoTypeMenu(groupChain: []).fields {
            XCTAssertNoThrow(try AutoTypeSequenceParser.parse(try XCTUnwrap(item.sequence)))
        }
    }

    // MARK: - Plan building

    func testNewlinesAndTabsInValuesTypeKeys() throws {
        var entry = try makeEntry(username: "alice")
        entry.notes = "line1\nline2\r\nx\ty"

        XCTAssertEqual(try plan("{NOTES}", for: entry).steps, [
            .text("line1"), .key(.enter, modifiers: []), .text("line2"), .key(.enter, modifiers: []),
            .text("x"), .key(.tab, modifiers: []), .text("y"),
        ])
    }

    func testTOTPTypesTheCurrentCode() throws {
        let secret = try EncryptedValue.encrypt("GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ", using: sessionKey)
        var entry = try makeEntry()
        entry.totpConfig = TOTPConfig(secret: secret)
        let date = Date(timeIntervalSince1970: 59)

        XCTAssertEqual(try plan("{TOTP}", for: entry, date: date).steps, [
            .text(TOTPGenerator.generateCode(config: try XCTUnwrap(entry.totpConfig), sessionKey: sessionKey, date: date)),
        ])
        XCTAssertEqual(try plan("{TOTP}", for: entry, date: date).steps, [.text("287082")])
    }

    func testMissingCustomFieldIsAnError() throws {
        let entry = try makeEntry(username: "alice")

        XCTAssertThrowsError(try plan("{USERNAME}{S:missing}", for: entry)) { error in
            XCTAssertEqual(error as? AutoTypeFailure, .missingField("missing"))
        }
    }

    func testCustomFieldsResolveAndDecideAuthentication() throws {
        var entry = try makeEntry(username: "alice")
        entry.customFields = ["PIN": "1234", "Account No": "42"]
        entry.protectedStringKeys = ["PIN"]

        XCTAssertEqual(try plan("{S:Account No}{S:pin}", for: entry).steps, [.text("42"), .text("1234")])
        XCTAssertFalse(try AutoTypeSequenceParser.parse("{USERNAME}").requiresAuthentication(for: entry))
        XCTAssertFalse(try AutoTypeSequenceParser.parse("{S:Account No}").requiresAuthentication(for: entry))
        XCTAssertTrue(try AutoTypeSequenceParser.parse("{S:PIN}").requiresAuthentication(for: entry))
    }

    func testClearFieldIsCommandABackspace() throws {
        let entry = try makeEntry(username: "alice")

        XCTAssertEqual(try plan("{CLEARFIELD}{USERNAME}", for: entry).steps, [
            .key(.character("a"), modifiers: .command), .key(.backspace, modifiers: []), .text("alice"),
        ])
    }

    func testTextFieldsDelaysAndKeysResolveInOrder() throws {
        var entry = try makeEntry(username: "alice", password: "pw")
        entry.title = "Mail"
        entry.url = "https://example.com"

        XCTAssertEqual(try plan("{TITLE}:{URL}{DELAY=50}{TAB 2}{PASSWORD}{DELAY 1000}~", for: entry).steps, [
            .text("Mail"), .text(":"), .text("https://example.com"), .setKeyDelay(.milliseconds(50)),
            .key(.tab, modifiers: []), .key(.tab, modifiers: []), .text("pw"),
            .delay(.milliseconds(1000)), .key(.enter, modifiers: []),
        ])
    }

    func testDelayOnlySequenceTypesNothing() throws {
        let entry = try makeEntry(username: "alice")

        XCTAssertFalse(try plan("{DELAY 100}", for: entry).typesAnything)
    }
}
#endif

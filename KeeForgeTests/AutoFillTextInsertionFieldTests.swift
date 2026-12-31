import CryptoKit
import XCTest
@testable import KeeForge

final class AutoFillTextInsertionFieldTests: XCTestCase {
    private let key = SymmetricKey(size: .bits256)
    private let secret = "JBSWY3DPEHPK3PXP"

    private func entry(
        title: String = "Login",
        username: String = "",
        password: String = "",
        totpSecret: String? = nil
    ) throws -> KPEntry {
        KPEntry(
            title: title,
            username: username,
            password: try .encrypt(password, using: key),
            totpConfig: try totpSecret.map { TOTPConfig(secret: try .encrypt($0, using: key)) }
        )
    }

    func testOffersOnlyThePresentFieldsInDisplayOrder() throws {
        XCTAssertEqual(
            AutoFillTextInsertionField.availableFields(for: try entry(username: "u", password: "p", totpSecret: secret)),
            [.username, .password, .verificationCode]
        )
        XCTAssertEqual(AutoFillTextInsertionField.availableFields(for: try entry(password: "p")), [.password])
        XCTAssertEqual(AutoFillTextInsertionField.availableFields(for: try entry(totpSecret: secret)), [.verificationCode])
        XCTAssertTrue(AutoFillTextInsertionField.availableFields(for: try entry()).isEmpty)
    }

    func testTitleIsNeverUsedAsAUsername() throws {
        let titled = try entry(title: "Bank", password: "p")
        XCTAssertNil(AutoFillTextInsertionField.username.text(for: titled, allEntries: [titled], sessionKey: key))
    }

    func testGeneratesTheCodeForTheSelectionTimeAndNeverTheSecret() throws {
        let login = try entry(totpSecret: secret)
        let config = try XCTUnwrap(login.totpConfig)
        let date = Date(timeIntervalSince1970: 1_000_000_000)

        let code = AutoFillTextInsertionField.verificationCode.text(for: login, allEntries: [login], sessionKey: key, date: date)

        XCTAssertEqual(code, TOTPGenerator.generateCode(config: config, sessionKey: key, date: date))
        XCTAssertNotEqual(code, secret)
        XCTAssertEqual(code?.count, 6)
    }

    func testUndecryptablePasswordInsertsNothing() throws {
        let login = try entry(password: "p")
        let otherKey = SymmetricKey(size: .bits256)
        XCTAssertNil(AutoFillTextInsertionField.password.text(for: login, allEntries: [login], sessionKey: otherKey))
    }

    func testResolvesFieldReferences() throws {
        let target = try entry(title: "Target", username: "shared-user", password: "shared-pass")
        let id = target.id.uuidString.replacingOccurrences(of: "-", with: "")
        let referencing = try entry(title: "Referencing", username: "{REF:U@I:\(id)}", password: "{REF:P@I:\(id)}")
        let all = [target, referencing]
        XCTAssertEqual(AutoFillTextInsertionField.username.text(for: referencing, allEntries: all, sessionKey: key), "shared-user")
        XCTAssertEqual(AutoFillTextInsertionField.password.text(for: referencing, allEntries: all, sessionKey: key), "shared-pass")
    }
}

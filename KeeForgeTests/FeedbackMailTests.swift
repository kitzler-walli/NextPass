import XCTest
@testable import KeeForge

final class FeedbackMailTests: XCTestCase {
    func testGeneralURLAddressesFeedbackInboxWithSubjectOnly() throws {
        let url = try XCTUnwrap(FeedbackMail.generalURL)
        let components = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false))

        XCTAssertEqual(components.scheme, "mailto")
        XCTAssertEqual(components.path, "feedback@app4that.at")
        XCTAssertEqual(components.queryItems?.map(\.name), ["subject"])
    }

    func testReservedCharactersStayInsideTheirField() throws {
        let url = try XCTUnwrap(FeedbackMail.url(subject: "A & B", body: "x=1+2&body=evil\nnext line"))
        let items = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)

        XCTAssertEqual(items.map(\.name), ["subject", "body"])
        XCTAssertEqual(items.first { $0.name == "subject" }?.value, "A & B")
        XCTAssertEqual(items.first { $0.name == "body" }?.value, "x=1+2&body=evil\nnext line")
        XCTAssertFalse(url.absoluteString.contains("+"))
    }

    func testOpenFailureURLCarriesCopyableDetails() throws {
        let failure = DatabaseOpenFailure(
            title: "Database File Unavailable",
            summary: "NextPass couldn't find the file.",
            technicalDetails: "The file couldn’t be opened. [NSCocoaErrorDomain 260]",
            errorCode: "file.not_found",
            category: .fileAccess,
            countsTowardFailedAttempts: false,
            canChooseDifferentFile: true,
            diagnostics: DatabaseOpenDiagnostics(lines: ["Device Model: iPhone16,2"])
        )

        let url = try XCTUnwrap(FeedbackMail.url(for: failure))
        let body = try XCTUnwrap(
            URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "body" }?.value
        )

        XCTAssertTrue(body.contains(failure.copyableDetails))
        XCTAssertTrue(body.contains("Error Code: file.not_found"))
        XCTAssertTrue(body.contains("Device Model: iPhone16,2"))
    }
}

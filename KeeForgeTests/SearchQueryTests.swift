import XCTest
@testable import KeeForge

final class SearchQueryTests: XCTestCase {
    private func matches(_ query: String, _ text: String) -> Bool {
        SearchQuery(query).matches(normalizedText: SearchQuery.normalize(text))
    }

    func testEveryWordMustMatchSomewhere() {
        XCTAssertTrue(matches("mail stephan", "Gmail\nstephan@example.com"))
        XCTAssertTrue(matches("stephan mail", "Gmail\nstephan@example.com"))
        XCTAssertFalse(matches("mail stephan", "Gmail\nanna@example.com"))
    }

    func testUnquotedWordsMatchInsideLongerWords() {
        XCTAssertTrue(matches("mail", "Gmail"))
    }

    func testQuotedWordMatchesOnlyTheWholeWord() {
        XCTAssertTrue(matches("\"mail\"", "Work mail"))
        XCTAssertTrue(matches("\"mail\"", "mail.example.com"))
        XCTAssertFalse(matches("\"mail\"", "Gmail"))
        XCTAssertFalse(matches("\"mail\"", "Mailbox"))
    }

    func testQuotedPhraseMatchesAsOneUnit() {
        XCTAssertTrue(matches("\"work mail\"", "My Work Mail"))
        XCTAssertFalse(matches("\"work mail\"", "Mail for work"))
    }

    func testQuotedAndUnquotedTermsCombine() {
        XCTAssertTrue(matches("\"mail\" steph", "Mail\nstephan"))
        XCTAssertFalse(matches("\"mail\" steph", "Gmail\nstephan"))
    }

    func testMatchingIgnoresCaseAndDiacritics() {
        XCTAssertTrue(matches("CAFE", "Café"))
        XCTAssertTrue(matches("\"cafe\"", "Café Wien"))
    }

    func testUnclosedQuoteMatchesLooselyWhileTyping() {
        XCTAssertTrue(matches("\"mai", "Gmail"))
    }

    func testBlankAndEmptyQuotesProduceNoTerms() {
        XCTAssertTrue(SearchQuery("   ").isEmpty)
        XCTAssertTrue(SearchQuery("\"\"").isEmpty)
    }
}

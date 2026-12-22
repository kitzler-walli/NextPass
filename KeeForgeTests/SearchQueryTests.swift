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

    func testMergeTargetMatchesWordsAcrossTitleUsernameAndGroup() {
        let option = DatabaseViewModel.MergeTargetOption(
            id: UUID(),
            title: "IONOS Email",
            username: "stephan@example.com",
            groupPath: "Database › Work"
        )
        XCTAssertTrue(SearchQuery("email work").matches(normalizedText: option.normalizedSearchText))
        XCTAssertTrue(SearchQuery("ionos stephan").matches(normalizedText: option.normalizedSearchText))
        XCTAssertFalse(SearchQuery("ionos private").matches(normalizedText: option.normalizedSearchText))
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

import Foundation

/// A parsed entry search: whitespace-separated words must all match as
/// substrings, and a `"quoted"` term must match as a whole word or phrase.
struct SearchQuery: Sendable, Equatable {
    enum Term: Sendable, Equatable {
        case substring(String)
        case exactWord(String)
    }

    let terms: [Term]

    init(_ text: String) {
        var terms: [Term] = []
        var remainder = Substring(text)

        while let quoteStart = remainder.firstIndex(of: "\"") {
            terms += Self.words(in: remainder[..<quoteStart])
            let afterQuote = remainder[remainder.index(after: quoteStart)...]
            guard let quoteEnd = afterQuote.firstIndex(of: "\"") else {
                // An unclosed quote is still being typed; match it loosely until it closes.
                remainder = afterQuote
                break
            }
            let phrase = Self.normalize(String(afterQuote[..<quoteEnd]))
                .split(whereSeparator: \.isWhitespace)
                .joined(separator: " ")
            if phrase.isEmpty == false {
                terms.append(.exactWord(phrase))
            }
            remainder = afterQuote[afterQuote.index(after: quoteEnd)...]
        }
        terms += Self.words(in: remainder)
        self.terms = terms
    }

    var isEmpty: Bool { terms.isEmpty }

    /// `text` must already be passed through `normalize(_:)`.
    func matches(normalizedText text: String) -> Bool {
        terms.allSatisfy { term in
            switch term {
            case .substring(let word):
                text.contains(word)
            case .exactWord(let phrase):
                Self.containsWholeWord(phrase, in: text)
            }
        }
    }

    static func normalize(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
            .lowercased()
    }

    private static func words(in text: Substring) -> [Term] {
        normalize(String(text))
            .split(whereSeparator: \.isWhitespace)
            .map { .substring(String($0)) }
    }

    private static func containsWholeWord(_ phrase: String, in text: String) -> Bool {
        var searchRange = text.startIndex..<text.endIndex
        while let match = text.range(of: phrase, range: searchRange) {
            let startsWord = match.lowerBound == text.startIndex
                || isWordCharacter(text[text.index(before: match.lowerBound)]) == false
            let endsWord = match.upperBound == text.endIndex
                || isWordCharacter(text[match.upperBound]) == false
            if startsWord && endsWord {
                return true
            }
            searchRange = text.index(after: match.lowerBound)..<text.endIndex
        }
        return false
    }

    private static func isWordCharacter(_ character: Character) -> Bool {
        character.isLetter || character.isNumber
    }
}

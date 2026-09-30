#if os(macOS) && KEEFORGE_AUTO_TYPE
import Foundation

/// Why a sequence does not parse. `position` is the zero-based character
/// offset of the offending `{`, `}`, or modifier.
struct AutoTypeSequenceError: Error, Sendable, Equatable {
    enum Kind: Sendable, Equatable {
        case unmatchedOpeningBrace
        case unmatchedClosingBrace
        /// The placeholder text between the braces.
        case unknownPlaceholder(String)
        case unsupportedPlaceholder(String)
        case invalidValue(String)
        case danglingModifier
    }

    var kind: Kind
    var position: Int

    var message: String {
        let position = position + 1
        switch kind {
        case .unmatchedOpeningBrace:
            return String(localized: "Unmatched “{” at position \(position).")
        case .unmatchedClosingBrace:
            return String(localized: "Unmatched “}” at position \(position).")
        case .unknownPlaceholder(let name):
            return String(localized: "Unknown placeholder “{\(name)}” at position \(position).")
        case .unsupportedPlaceholder(let name):
            return String(localized: "NextPass doesn't support “{\(name)}” at position \(position).")
        case .invalidValue(let name):
            return String(localized: "The number in “{\(name)}” at position \(position) is invalid or too large.")
        case .danglingModifier:
            return String(localized: "The modifier at position \(position) must be followed by a key or character.")
        }
    }
}

/// KeePassXC's Auto-Type sequence grammar: `{PLACEHOLDER}`s, `{KEY n}`
/// repeats, `{DELAY n}` / `{DELAY=n}`, the modifier prefixes `+ ^ % #`, `~`
/// for Enter, and literal characters.
enum AutoTypeSequenceParser {
    static let maximumRepeat = 100
    static let maximumDelay = 10_000
    static let maximumKeyDelay = 500

    private static let literalEscapes: Set<Character> = ["+", "^", "%", "~", "#", "(", ")", "[", "]", "{", "}"]

    private static let modifierPrefixes: [Character: AutoTypeModifiers] = [
        "+": .shift, "^": .control, "%": .option, "#": .command,
    ]

    private static let fields: [String: AutoTypeField] = [
        "USERNAME": .username, "PASSWORD": .password, "TITLE": .title,
        "URL": .url, "NOTES": .notes, "TOTP": .totp,
    ]

    private static let keys: [String: AutoTypeKey] = {
        var keys: [String: AutoTypeKey] = [
            "TAB": .tab, "ENTER": .enter, "SPACE": .space,
            "BS": .backspace, "BKSP": .backspace, "BACKSPACE": .backspace,
            "DEL": .delete, "DELETE": .delete, "INS": .insert, "INSERT": .insert,
            "ESC": .escape, "UP": .up, "DOWN": .down, "LEFT": .left, "RIGHT": .right,
            "HOME": .home, "END": .end, "PGUP": .pageUp, "PGDN": .pageDown,
        ]
        for number in 1...16 {
            keys["F\(number)"] = .function(number)
        }
        return keys
    }()

    /// The epic's out-of-scope KeePass placeholders, by name.
    private static let unsupported: Set<String> = [
        "PICKCHARS", "T-CONV", "T-REPLACE-RX", "APPACTIVATE", "BEEP",
        "VKEY", "VKEY-NX", "VKEY-EX", "C", "MODE",
    ]

    static func parse(_ source: String) throws(AutoTypeSequenceError) -> AutoTypeSequence {
        let characters = Array(source)
        var tokens: [AutoTypeToken] = []
        var text = ""
        var modifiers: AutoTypeModifiers = []
        var modifierPosition: Int?
        var index = 0

        func flushText() {
            if text.isEmpty == false { tokens.append(.text(text)) }
            text = ""
        }

        func emit(_ newTokens: [AutoTypeToken]) {
            flushText()
            tokens += newTokens
            modifiers = []
            modifierPosition = nil
        }

        func appendCharacter(_ character: Character) {
            if modifiers.isEmpty {
                text.append(character)
            } else {
                emit([.key(.character(character), modifiers: modifiers)])
            }
        }

        while index < characters.count {
            let character = characters[index]
            if let modifier = modifierPrefixes[character] {
                modifiers.insert(modifier)
                if modifierPosition == nil { modifierPosition = index }
                index += 1
            } else if character == "~" {
                emit([.key(.enter, modifiers: modifiers)])
                index += 1
            } else if character == "}" {
                throw AutoTypeSequenceError(kind: .unmatchedClosingBrace, position: index)
            } else if character == "{" {
                let start = index
                let content: String
                if index + 2 < characters.count, characters[index + 1] == "}", characters[index + 2] == "}" {
                    content = "}"
                    index += 3
                } else if let close = characters[(index + 1)...].firstIndex(of: "}") {
                    content = String(characters[(index + 1)..<close])
                    index = close + 1
                } else {
                    throw AutoTypeSequenceError(kind: .unmatchedOpeningBrace, position: start)
                }

                if content.count == 1, let literal = content.first, literalEscapes.contains(literal) {
                    appendCharacter(literal)
                    continue
                }
                let placeholder = try parsePlaceholder(content, at: start)
                switch placeholder {
                case .keys(let key, let count):
                    emit(Array(repeating: .key(key, modifiers: modifiers), count: count))
                case .tokens(let newTokens):
                    if let modifierPosition {
                        throw AutoTypeSequenceError(kind: .danglingModifier, position: modifierPosition)
                    }
                    emit(newTokens)
                }
            } else {
                appendCharacter(character)
                index += 1
            }
        }

        if let modifierPosition {
            throw AutoTypeSequenceError(kind: .danglingModifier, position: modifierPosition)
        }
        flushText()
        return AutoTypeSequence(tokens: tokens)
    }

    private enum Placeholder {
        /// A key, repeated; modifiers apply to every press.
        case keys(AutoTypeKey, count: Int)
        /// Anything a modifier cannot apply to.
        case tokens([AutoTypeToken])
    }

    private static func parsePlaceholder(_ content: String, at position: Int) throws(AutoTypeSequenceError) -> Placeholder {
        let upper = content.uppercased()

        if upper.hasPrefix("S:"), content.count > 2 {
            return .tokens([.field(.custom(String(content.dropFirst(2))))])
        }
        if upper.hasPrefix("DELAY=") {
            let milliseconds = try number(upper.dropFirst("DELAY=".count), max: maximumKeyDelay, content: content, at: position)
            return .tokens([.setKeyDelay(.milliseconds(milliseconds))])
        }

        let parts = upper.split(separator: " ", maxSplits: 1, omittingEmptySubsequences: true)
        let name = parts.first.map(String.init) ?? ""
        let argument = parts.count > 1 ? parts[1] : nil

        if let field = fields[name], argument == nil {
            return .tokens([.field(field)])
        }
        if name == "CLEARFIELD", argument == nil {
            return .tokens([.key(.character("a"), modifiers: .command), .key(.backspace)])
        }
        if name == "DELAY", let argument {
            let milliseconds = try number(argument, max: maximumDelay, content: content, at: position)
            return .tokens([.delay(.milliseconds(milliseconds))])
        }
        if let key = keys[name] {
            guard let argument else { return .keys(key, count: 1) }
            return .keys(key, count: try number(argument, max: maximumRepeat, content: content, at: position))
        }

        let bareName = upper.prefix { $0 != " " && $0 != ":" && $0 != "=" }
        if unsupported.contains(String(bareName)) {
            throw AutoTypeSequenceError(kind: .unsupportedPlaceholder(content), position: position)
        }
        throw AutoTypeSequenceError(kind: .unknownPlaceholder(content), position: position)
    }

    private static func number(
        _ text: Substring,
        max: Int,
        content: String,
        at position: Int
    ) throws(AutoTypeSequenceError) -> Int {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard trimmed.allSatisfy(\.isASCII), let value = Int(trimmed), (0...max).contains(value) else {
            throw AutoTypeSequenceError(kind: .invalidValue(content), position: position)
        }
        return value
    }
}
#endif

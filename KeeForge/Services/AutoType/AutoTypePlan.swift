#if os(macOS) && KEEFORGE_AUTO_TYPE
import CryptoKit
import Foundation

/// An entry field a sequence types. Resolved only when the plan is built.
enum AutoTypeField: Sendable, Equatable {
    case username
    case password
    case title
    case url
    case notes
    case totp
    /// `{S:name}`, the name exactly as written in the sequence.
    case custom(String)
}

/// A named key, typed by virtual keycode rather than as text. `character`
/// is a key pressed together with modifiers (`^a`, `#v`), resolved through
/// the keyboard layout when typing.
enum AutoTypeKey: Sendable, Equatable {
    case tab
    case enter
    case space
    case backspace
    case delete
    case insert
    case escape
    case up
    case down
    case left
    case right
    case home
    case end
    case pageUp
    case pageDown
    /// F1–F16.
    case function(Int)
    case character(Character)
}

struct AutoTypeModifiers: OptionSet, Sendable, Hashable {
    let rawValue: Int

    static let shift = AutoTypeModifiers(rawValue: 1 << 0)
    static let control = AutoTypeModifiers(rawValue: 1 << 1)
    static let option = AutoTypeModifiers(rawValue: 1 << 2)
    static let command = AutoTypeModifiers(rawValue: 1 << 3)
}

/// One element of an unresolved sequence: what to type, before any secret is read.
enum AutoTypeToken: Sendable, Equatable {
    case text(String)
    case field(AutoTypeField)
    case key(AutoTypeKey, modifiers: AutoTypeModifiers = [])
    case delay(Duration)
    case setKeyDelay(Duration)
}

/// An unresolved keystroke sequence. It carries no secret values, so it can be
/// inspected — for the Touch ID gate — before anything is decrypted.
struct AutoTypeSequence: Sendable, Equatable {
    var tokens: [AutoTypeToken]

    var isEmpty: Bool {
        tokens.isEmpty
    }

    /// Whether typing this for `entry` reads the password or a protected custom field.
    func requiresAuthentication(for entry: KPEntry) -> Bool {
        tokens.contains { token in
            guard case .field(let field) = token else { return false }
            switch field {
            case .password:
                return true
            case .custom(let name):
                return entry.autoTypeCustomFieldKey(named: name).map(entry.protectedStringKeys.contains) ?? false
            case .username, .title, .url, .notes, .totp:
                return false
            }
        }
    }

    /// The first `{S:…}` whose field `entry` does not have. Checked before
    /// anything is typed, so a bad sequence never types partially.
    func missingCustomField(in entry: KPEntry) -> String? {
        for token in tokens {
            if case .field(.custom(let name)) = token, entry.autoTypeCustomFieldKey(named: name) == nil {
                return name
            }
        }
        return nil
    }

    /// The entry's own sequence, else the nearest group's, else the built-in default.
    static func effective(for entry: KPEntry, groupChain: [KPGroup]) throws -> AutoTypeSequence {
        guard let source = entry.effectiveAutoTypeSequence(groupChain: groupChain) else {
            return defaultSequence(for: entry)
        }
        return try AutoTypeSequenceParser.parse(source)
    }

    /// KeePassXC's fallback, shortened when the username or the password is empty.
    static func defaultSequence(for entry: KPEntry) -> AutoTypeSequence {
        let hasUsername = entry.username.isEmpty == false
        switch (hasUsername, entry.hasPassword) {
        case (true, true):
            return AutoTypeSequence(tokens: [.field(.username), .key(.tab), .field(.password), .key(.enter)])
        case (false, true):
            return AutoTypeSequence(tokens: [.field(.password), .key(.enter)])
        case (true, false):
            return AutoTypeSequence(tokens: [.field(.username), .key(.enter)])
        case (false, false):
            return AutoTypeSequence(tokens: [])
        }
    }
}

/// The Perform Auto-Type submenu, as in KeePassXC: the effective sequence,
/// then fixed sequences that type a single field.
struct AutoTypeMenu: Sendable, Equatable {
    struct Item: Sendable, Equatable, Identifiable {
        /// Identifier suffix, stable across entries.
        let id: String
        /// The sequence as written; it is also the item's title.
        let title: String
        /// What to type; nil types the entry's effective sequence.
        let sequence: String?
        let isEnabled: Bool
    }

    let effective: Item
    let fields: [Item]
}

extension KPEntry {
    func autoTypeMenu(groupChain: [KPGroup]) -> AutoTypeMenu {
        let custom = effectiveAutoTypeSequence(groupChain: groupChain)
        let effective = AutoTypeMenu.Item(
            id: "sequence",
            title: custom ?? EntryAutoTypeForm.builtInSequence(username: username, hasPassword: hasPassword),
            sequence: nil,
            isEnabled: custom != nil || AutoTypeSequence.defaultSequence(for: self).isEmpty == false
        )

        func pair(_ id: String, _ placeholder: String, _ isEnabled: Bool) -> [AutoTypeMenu.Item] {
            [
                AutoTypeMenu.Item(id: id, title: placeholder, sequence: placeholder, isEnabled: isEnabled),
                AutoTypeMenu.Item(id: "\(id)-enter", title: "\(placeholder){ENTER}", sequence: "\(placeholder){ENTER}", isEnabled: isEnabled),
            ]
        }
        var fields = pair("username", "{USERNAME}", username.isEmpty == false)
            + pair("password", "{PASSWORD}", hasPassword)
        if hasTOTP {
            fields.append(AutoTypeMenu.Item(id: "totp", title: "{TOTP}", sequence: "{TOTP}", isEnabled: true))
        }
        fields += pair("url", "{URL}", url.isEmpty == false)
        return AutoTypeMenu(effective: effective, fields: fields)
    }

    /// The custom field `{S:name}` refers to: an exact match, else the only
    /// case-insensitive one (KeePass matches placeholders case-insensitively).
    func autoTypeCustomFieldKey(named name: String) -> String? {
        if customFields[name] != nil { return name }
        let matches = customFields.keys.filter { $0.caseInsensitiveCompare(name) == .orderedSame }
        return matches.count == 1 ? matches.first : nil
    }
}

/// One step of a resolved plan. Text steps hold plaintext; a plan lives only in
/// the typing task and is dropped when typing ends.
enum AutoTypeStep: Sendable, Equatable {
    case text(String)
    case key(AutoTypeKey, modifiers: AutoTypeModifiers)
    case delay(Duration)
    case setKeyDelay(Duration)
}

struct AutoTypePlan: Sendable, Equatable {
    var steps: [AutoTypeStep]

    /// Whether running the plan would post any keystroke.
    var typesAnything: Bool {
        steps.contains { step in
            switch step {
            case .text, .key: true
            case .delay, .setKeyDelay: false
            }
        }
    }

    /// The first modified character `layout` has no key for.
    func firstUnavailableShortcut(in layout: AutoTypeKeyboardLayout) -> Character? {
        for step in steps {
            if case .key(.character(let character), let modifiers) = step,
               layout.keystroke(for: .character(character), modifiers: modifiers) == nil {
                return character
            }
        }
        return nil
    }
}

/// Resolves a sequence against one entry, off the main actor. Values go
/// through the same reference resolution copying uses.
struct AutoTypeFieldResolver: Sendable {
    let sessionKey: SymmetricKey
    let references: FieldReferenceResolver

    func plan(for sequence: AutoTypeSequence, entry: KPEntry, date: Date = Date()) throws -> AutoTypePlan {
        if let missing = sequence.missingCustomField(in: entry) {
            throw AutoTypeFailure.missingField(missing)
        }
        var steps: [AutoTypeStep] = []
        for token in sequence.tokens {
            switch token {
            case .text(let text):
                Self.append(text, to: &steps)
            case .field(let field):
                Self.append(value(of: field, in: entry, date: date), to: &steps)
            case .key(let key, let modifiers):
                steps.append(.key(key, modifiers: modifiers))
            case .delay(let duration):
                steps.append(.delay(duration))
            case .setKeyDelay(let duration):
                steps.append(.setKeyDelay(duration))
            }
        }
        return AutoTypePlan(steps: steps)
    }

    func value(of field: AutoTypeField, in entry: KPEntry, date: Date = Date()) -> String {
        switch field {
        case .username:
            return references.resolve(entry.username)
        case .password:
            guard let plaintext = try? entry.password.decrypt(using: sessionKey) else { return "" }
            return references.resolve(plaintext)
        case .title:
            return references.resolve(entry.title)
        case .url:
            return references.resolve(entry.url)
        case .notes:
            return references.resolve(entry.notes)
        case .totp:
            guard let config = entry.totpConfig,
                  let secret = TOTPGenerator.resolveSecret(config: config, sessionKey: sessionKey)
            else { return "" }
            return TOTPGenerator.generateCode(config: config, resolvedSecret: secret, date: date)
        case .custom(let name):
            guard let key = entry.autoTypeCustomFieldKey(named: name), let value = entry.customFields[key] else { return "" }
            return references.resolve(value)
        }
    }

    /// Newlines type Enter and tabs type Tab, so multi-line values move
    /// between fields the way a person typing them would.
    private static func append(_ text: String, to steps: inout [AutoTypeStep]) {
        var pending = ""
        func flush() {
            if pending.isEmpty == false { steps.append(.text(pending)) }
            pending = ""
        }
        for character in text {
            if character.isNewline {
                flush()
                steps.append(.key(.enter, modifiers: []))
            } else if character == "\t" {
                flush()
                steps.append(.key(.tab, modifiers: []))
            } else {
                pending.append(character)
            }
        }
        flush()
    }
}
#endif

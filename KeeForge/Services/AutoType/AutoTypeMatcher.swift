#if os(macOS) && KEEFORGE_AUTO_TYPE
import Foundation

/// One unlocked database the hotkey searches.
struct AutoTypeDatabase {
    let id: UUID
    let name: String
    let root: KPGroup
}

/// A picker row: one entry typed with one sequence.
struct AutoTypeCandidate: Identifiable, Equatable, Sendable {
    enum Reason: Equatable, Sendable {
        /// An association whose pattern matched the app; the pattern is shown.
        case window(String)
        case title
        case url
        /// Not a match: found by searching all entries.
        case search
    }

    let databaseID: UUID
    let databaseName: String
    let entryID: UUID
    let title: String
    let username: String
    let url: String
    /// A matched association's own sequence; `nil` types the entry's effective one.
    let sequence: String?
    let reason: Reason

    var id: String {
        "\(entryKey)/\(sequence ?? "")"
    }

    /// The entry across databases; copies of one database share entry UUIDs.
    var entryKey: String {
        "\(databaseID)/\(entryID)"
    }
}

/// Finds the entries whose Auto-Type fits an app, by its name and bundle ID
/// only (no window titles; see the epic). Pure, so every rule is unit-tested.
enum AutoTypeMatcher {
    /// Rows for `target`, in tree order: associations first, then title, then
    /// URL for each entry, one row per distinct sequence.
    static func matches(for target: AutoTypeTarget, in databases: [AutoTypeDatabase], now: Date = .now) -> [AutoTypeCandidate] {
        let name = target.name ?? ""
        let bundleIdentifier = target.bundleIdentifier ?? ""
        let subjects = [name, bundleIdentifier].filter { $0.isEmpty == false }
        guard subjects.isEmpty == false else { return [] }

        return databases.flatMap { database in
            eligibleEntries(in: database.root, now: now).flatMap { entry, groupChain in
                let effective = entry.effectiveAutoTypeSequence(groupChain: groupChain) ?? ""
                var seenSequences: Set<String> = []
                var rows: [AutoTypeCandidate] = []
                func add(sequence: String?, reason: AutoTypeCandidate.Reason) {
                    guard seenSequences.insert(sequence ?? effective).inserted else { return }
                    rows.append(candidate(entry, in: database, sequence: sequence, reason: reason))
                }

                for association in entry.autoType?.associations ?? []
                where subjects.contains(where: { windowPattern(association.window, matches: $0) }) {
                    let own = association.keystrokeSequence.flatMap { $0.isEmpty ? nil : $0 }
                    add(sequence: own, reason: .window(association.window))
                }
                if name.isEmpty == false, containsWord(name, in: entry.title) {
                    add(sequence: nil, reason: .title)
                }
                if urlMatches(entry.url, name: name, bundleIdentifier: bundleIdentifier) {
                    add(sequence: nil, reason: .url)
                }
                return rows
            }
        }
    }

    /// Entries whose `entryKey` is not in `excluding` and whose title,
    /// username, or URL contains `query`, each with its effective sequence.
    static func search(
        _ query: String,
        in databases: [AutoTypeDatabase],
        excluding excludedKeys: Set<String>,
        now: Date = .now
    ) -> [AutoTypeCandidate] {
        let query = query.trimmingCharacters(in: .whitespaces)
        guard query.isEmpty == false else { return [] }
        return databases.flatMap { database in
            eligibleEntries(in: database.root, now: now).compactMap { entry, _ in
                let row = candidate(entry, in: database, sequence: nil, reason: .search)
                guard excludedKeys.contains(row.entryKey) == false, row.contains(query) else { return nil }
                return row
            }
        }
    }

    /// KeePassXC's rule: `//…//` is a case-insensitive regex that may match
    /// anywhere; anything else must match the whole string, `*` standing for
    /// any run of characters. An invalid regex never matches.
    static func windowPattern(_ pattern: String, matches value: String) -> Bool {
        let regexPattern: String
        if pattern.count > 4, pattern.hasPrefix("//"), pattern.hasSuffix("//") {
            regexPattern = String(pattern.dropFirst(2).dropLast(2))
        } else {
            let parts = pattern.components(separatedBy: "*").map(NSRegularExpression.escapedPattern(for:))
            regexPattern = "^" + parts.joined(separator: ".*") + "$"
        }
        guard let regex = try? NSRegularExpression(pattern: regexPattern, options: [.caseInsensitive, .dotMatchesLineSeparators]) else {
            return false
        }
        return regex.firstMatch(in: value, range: NSRange(value.startIndex..., in: value)) != nil
    }

    /// Whether `word` appears in `text` case-insensitively, not flanked by
    /// letters or digits: "Slack" is in "Slack work" but not in "Slacker".
    static func containsWord(_ word: String, in text: String) -> Bool {
        let pattern = "(?<![\\p{L}\\p{N}])" + NSRegularExpression.escapedPattern(for: word) + "(?![\\p{L}\\p{N}])"
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) else { return false }
        return regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
    }

    static func urlMatches(_ url: String, name: String, bundleIdentifier: String) -> Bool {
        guard let host = host(of: url) else { return false }
        if let lastComponent = bundleIdentifier.split(separator: ".").last, host.contains(lastComponent.lowercased()) {
            return true
        }
        return name.isEmpty == false && containsWord(name, in: host)
    }

    private static func host(of url: String) -> String? {
        let trimmed = url.trimmingCharacters(in: .whitespaces)
        guard trimmed.isEmpty == false else { return nil }
        let absolute = trimmed.contains("://") ? trimmed : "https://" + trimmed
        return URLComponents(string: absolute)?.host?.lowercased()
    }

    /// Entries Auto-Type may type, with their group chains: enabled, not
    /// expired, and outside the recycle bin.
    private static func eligibleEntries(in root: KPGroup, now: Date) -> [(KPEntry, [KPGroup])] {
        var result: [(KPEntry, [KPGroup])] = []
        func visit(_ group: KPGroup, chain: [KPGroup]) {
            guard group.id != root.recycleBinUUID else { return }
            let chain = chain + [group]
            for entry in group.entries where entry.isExpired(at: now) == false && entry.isAutoTypeEnabled(groupChain: chain) {
                result.append((entry, chain))
            }
            for child in group.groups {
                visit(child, chain: chain)
            }
        }
        visit(root, chain: [])
        return result
    }

    private static func candidate(
        _ entry: KPEntry,
        in database: AutoTypeDatabase,
        sequence: String?,
        reason: AutoTypeCandidate.Reason
    ) -> AutoTypeCandidate {
        AutoTypeCandidate(
            databaseID: database.id,
            databaseName: database.name,
            entryID: entry.id,
            title: entry.title,
            username: entry.username,
            url: entry.url,
            sequence: sequence,
            reason: reason
        )
    }
}

extension AutoTypeCandidate {
    func contains(_ query: String) -> Bool {
        [title, username, url].contains { $0.localizedCaseInsensitiveContains(query) }
    }
}
#endif

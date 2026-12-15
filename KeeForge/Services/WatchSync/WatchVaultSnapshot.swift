import Foundation

/// What the iPhone sends the Watch for one database: every entry carrying the
/// Apple Watch tag, in plaintext. Compiled into both the app and the Watch app,
/// so it stays Foundation-only.
struct WatchVaultSnapshot: Codable, Sendable, Equatable {
    static let tag = "Apple Watch"

    struct Entry: Codable, Sendable, Hashable, Identifiable {
        let id: UUID
        let title: String
        let username: String
        let password: String
        let url: String
        let notes: String
        let totp: TOTP?
    }

    struct TOTP: Codable, Sendable, Hashable {
        let secret: Data
        let algorithm: TOTPAlgorithm
        let digits: Int
        let period: Int
    }

    /// The iPhone's own ID for the database. A new or restored iPhone, or a
    /// database added again, gets a new one.
    let databaseID: UUID
    /// The KDBX root group's UUID: the same on every iPhone that opens the file.
    var fileID: UUID?
    let databaseName: String
    let entries: [Entry]
    /// Every database the sending iPhone lists. A copy of a file kept beside
    /// its original shares `fileID` and entry UUIDs with it, and must survive.
    var listedDatabaseIDs: [UUID]?
    /// Set by the Watch when it stores the snapshot.
    var receivedAt: Date?

    /// Whether `other` is an earlier copy of this database sent under another
    /// `databaseID`, which only the iPhone that sent it could have cleared.
    /// Entry UUIDs come from the file too, and identify copies stored before
    /// `fileID` existed; two known, different files never match.
    func supersedes(_ other: WatchVaultSnapshot) -> Bool {
        guard other.databaseID != databaseID,
              let listedDatabaseIDs, listedDatabaseIDs.contains(other.databaseID) == false else { return false }
        if let fileID, let otherFileID = other.fileID { return fileID == otherFileID }
        let ownEntryIDs = Set(entries.map(\.id))
        return other.entries.contains { ownEntryIDs.contains($0.id) }
    }

    static func isWatchTag(_ tag: String) -> Bool {
        tag.compare(Self.tag, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame
    }
}

/// The `transferUserInfo` envelope. A database with no tagged entries left is
/// sent as an empty snapshot; `removedDatabaseID` clears one the iPhone forgot.
enum WatchSyncMessage: Sendable {
    private static let snapshotKey = "snapshot"
    private static let removedDatabaseIDKey = "removedDatabaseID"

    case snapshot(WatchVaultSnapshot)
    case removed(databaseID: UUID)

    var databaseID: UUID {
        switch self {
        case .snapshot(let snapshot): snapshot.databaseID
        case .removed(let databaseID): databaseID
        }
    }

    func userInfo() throws -> [String: Any] {
        switch self {
        case .snapshot(let snapshot):
            [Self.snapshotKey: try JSONEncoder().encode(snapshot)]
        case .removed(let databaseID):
            [Self.removedDatabaseIDKey: databaseID.uuidString]
        }
    }

    init?(userInfo: [String: Any]) {
        if let data = userInfo[Self.snapshotKey] as? Data,
           let snapshot = try? JSONDecoder().decode(WatchVaultSnapshot.self, from: data) {
            self = .snapshot(snapshot)
        } else if let rawID = userInfo[Self.removedDatabaseIDKey] as? String,
                  let databaseID = UUID(uuidString: rawID) {
            self = .removed(databaseID: databaseID)
        } else {
            return nil
        }
    }
}

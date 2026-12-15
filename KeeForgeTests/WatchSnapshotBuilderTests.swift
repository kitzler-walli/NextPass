import CryptoKit
import XCTest
@testable import KeeForge

final class WatchSnapshotBuilderTests: XCTestCase {
    private let sessionKey = SymmetricKey(size: .bits256)
    private let databaseID = UUID()

    func testSelectsOwnAndInheritedWatchTagsAndSkipsTheRecycleBin() throws {
        let own = entry("Own", tags: ["apple watch"])
        let inherited = entry("Inherited")
        let untagged = entry("Untagged", tags: ["Work"])
        let recycled = entry("Recycled", tags: ["Apple Watch"])
        let recycleBin = KPGroup(name: "Recycle Bin", tags: ["Apple Watch"], entries: [recycled])
        let root = KPGroup(
            name: "Root",
            entries: [own, untagged],
            groups: [
                KPGroup(name: "Watch Group", tags: ["Apple Watch"], entries: [inherited]),
                recycleBin,
            ],
            recycleBinUUID: recycleBin.id
        )

        let snapshot = build(root)

        XCTAssertEqual(snapshot.entries.map(\.title), ["Inherited", "Own"])
        XCTAssertEqual(snapshot.databaseID, databaseID)
        XCTAssertEqual(snapshot.databaseName, "Personal")
    }

    func testDecryptsEveryShownFieldAndTheTOTPSecret() throws {
        let secret = Data("12345678901234567890".utf8)
        let tagged = KPEntry(
            title: "Bank",
            username: "alice",
            password: try EncryptedValue.encrypt("s3cret", using: sessionKey),
            url: "https://bank.example",
            notes: "PIN in the safe",
            tags: ["Apple Watch"],
            totpConfig: TOTPConfig(
                secret: try EncryptedValue.encrypt(TOTPGenerator.base32Encode(secret), using: sessionKey),
                period: 30,
                digits: 8,
                algorithm: .sha1
            )
        )

        let watchEntry = try XCTUnwrap(build(KPGroup(name: "Root", entries: [tagged])).entries.first)

        XCTAssertEqual(watchEntry.username, "alice")
        XCTAssertEqual(watchEntry.password, "s3cret")
        XCTAssertEqual(watchEntry.url, "https://bank.example")
        XCTAssertEqual(watchEntry.notes, "PIN in the safe")
        let totp = try XCTUnwrap(watchEntry.totp)
        XCTAssertEqual(totp.secret, secret)
        XCTAssertEqual(totp.digits, 8)
        XCTAssertEqual(
            TOTPCode.generate(
                key: SymmetricKey(data: totp.secret),
                algorithm: totp.algorithm,
                digits: totp.digits,
                period: totp.period,
                date: Date(timeIntervalSince1970: 59)
            ),
            "94287082"
        )
    }

    func testSyncMessagesRoundTripThroughUserInfo() throws {
        let snapshot = build(KPGroup(name: "Root", entries: [entry("Own", tags: ["Apple Watch"])]))

        let sent = try WatchSyncMessage.snapshot(snapshot).userInfo()
        guard case .snapshot(let received) = WatchSyncMessage(userInfo: sent) else {
            return XCTFail("Snapshot message did not decode")
        }
        XCTAssertEqual(received, snapshot)

        let removal = try WatchSyncMessage.removed(databaseID: databaseID).userInfo()
        XCTAssertEqual(WatchSyncMessage(userInfo: removal)?.databaseID, databaseID)
        XCTAssertNil(WatchSyncMessage(userInfo: ["unrelated": true]))
    }

    private func entry(_ title: String, tags: [String] = []) -> KPEntry {
        KPEntry(title: title, tags: tags)
    }

    func testFileIDIsTheRootGroupInsideTheParsersWrapper() {
        let fileRoot = KPGroup(name: "Personal", entries: [entry("Own", tags: ["Apple Watch"])])
        XCTAssertEqual(build(KPGroup(name: "Root", groups: [fileRoot])).fileID, fileRoot.id)
        XCTAssertNil(build(KPGroup(name: "Root", entries: [entry("Own", tags: ["Apple Watch"])])).fileID)
    }

    func testSnapshotSupersedesEarlierCopiesOfTheSameDatabaseOnly() {
        let shared = watchEntry("Bank")
        let fileID = UUID()
        func stored(fileID: UUID? = nil, entries: [WatchVaultSnapshot.Entry]) -> WatchVaultSnapshot {
            WatchVaultSnapshot(databaseID: UUID(), fileID: fileID, databaseName: "Old", entries: entries)
        }
        func incoming(entries: [WatchVaultSnapshot.Entry], listed: [UUID]?) -> WatchVaultSnapshot {
            WatchVaultSnapshot(
                databaseID: databaseID, fileID: fileID, databaseName: "Personal", entries: entries, listedDatabaseIDs: listed
            )
        }
        let current = incoming(entries: [shared], listed: [databaseID])

        XCTAssertTrue(current.supersedes(stored(fileID: fileID, entries: [watchEntry("Retagged")])), "same file")
        XCTAssertTrue(current.supersedes(stored(entries: [shared, watchEntry("Untagged Since")])), "stored before fileID existed")
        XCTAssertFalse(current.supersedes(stored(fileID: UUID(), entries: [shared])), "two known files never match")
        XCTAssertFalse(current.supersedes(stored(entries: [watchEntry("Other")])))
        XCTAssertFalse(current.supersedes(current), "its own item is replaced by saving, not by cleanup")

        let copy = stored(fileID: fileID, entries: [shared])
        XCTAssertFalse(
            incoming(entries: [shared], listed: [databaseID, copy.databaseID]).supersedes(copy),
            "a copy the iPhone still lists stays"
        )
        XCTAssertFalse(incoming(entries: [shared], listed: nil).supersedes(copy), "an older iPhone app clears nothing")

        let emptied = incoming(entries: [], listed: [databaseID])
        XCTAssertTrue(emptied.supersedes(stored(fileID: fileID, entries: [shared])))
        XCTAssertFalse(emptied.supersedes(stored(entries: [shared])))
    }

    func testStoredSnapshotsFromBeforeFileIDStillDecode() throws {
        let legacy = Data(#"{"databaseID":"\#(databaseID.uuidString)","databaseName":"Personal","entries":[]}"#.utf8)
        let decoded = try JSONDecoder().decode(WatchVaultSnapshot.self, from: legacy)
        XCTAssertNil(decoded.fileID)
        XCTAssertNil(decoded.receivedAt)
    }

    private func watchEntry(_ title: String) -> WatchVaultSnapshot.Entry {
        WatchVaultSnapshot.Entry(id: UUID(), title: title, username: "", password: "", url: "", notes: "", totp: nil)
    }

    private func build(_ root: KPGroup) -> WatchVaultSnapshot {
        WatchSnapshotBuilder.snapshot(root: root, databaseID: databaseID, databaseName: "Personal", sessionKey: sessionKey)
    }
}

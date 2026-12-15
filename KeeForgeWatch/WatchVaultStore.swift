import Foundation
import LocalAuthentication
import Observation
import os
import WatchConnectivity

/// Receives snapshots from the iPhone and keeps them in the Keychain so they
/// stay usable with the iPhone out of reach.
///
/// Plaintext lives in memory only while the app is active: `unload()` drops it
/// when the app leaves the foreground and `load()` reads it back.
@MainActor
@Observable
final class WatchVaultStore: NSObject {
    enum Availability: Equatable {
        case available
        case needsPasscode
    }

    private(set) var snapshots: [WatchVaultSnapshot] = []
    private(set) var availability: Availability = .available

    /// Messages that arrived while the Watch was locked, retried by `load()`.
    /// A transfer is consumed on delivery, so dropping one would lose the
    /// update until the iPhone next publishes.
    private var messagesAwaitingUnlock: [UUID: WatchSyncMessage] = [:]
    private var isInForeground = false

    private nonisolated static let logger = Logger(subsystem: "KeeForgeWatch", category: "Vault")

    func activate() {
        guard WCSession.isSupported(), WCSession.default.delegate == nil else { return }
        let session = WCSession.default
        session.delegate = self
        session.activate()
    }

    /// Keeps a WatchConnectivity background task alive until the session has
    /// delivered everything it was woken for.
    func receivePendingContent() async {
        activate()
        let session = WCSession.default
        let deadline = ContinuousClock.now + .seconds(20)
        while session.activationState != .activated || session.hasContentPending, ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(200))
        }
    }

    func load() {
        isInForeground = true
        #if DEBUG
        // App Store screenshots: the simulator drops `transferUserInfo`, so
        // show the fictional vault from TestFixtures/screenshots.kdbx instead.
        if ProcessInfo.processInfo.arguments.contains("-screenshot-demo") {
            availability = .available
            snapshots = [Self.screenshotDemo]
            return
        }
        #endif
        guard Self.hasPasscode() else {
            availability = .needsPasscode
            snapshots = []
            return
        }
        availability = .available

        let pending = messagesAwaitingUnlock.values
        messagesAwaitingUnlock.removeAll()
        pending.forEach(apply)

        do {
            snapshots = try WatchVaultKeychain.loadAll()
                .filter { $0.entries.isEmpty == false }
                .sorted { $0.databaseName.localizedStandardCompare($1.databaseName) == .orderedAscending }
        } catch {
            Self.logger.error("Could not read synced entries: \(String(describing: error), privacy: .public)")
        }
    }

    func unload() {
        isInForeground = false
        snapshots = []
    }

    /// The only way entries leave the Watch without the iPhone: nothing
    /// expires, and an unreachable iPhone removes nothing.
    func remove(_ snapshot: WatchVaultSnapshot) {
        messagesAwaitingUnlock[snapshot.databaseID] = nil
        do {
            try WatchVaultKeychain.delete(databaseID: snapshot.databaseID)
        } catch {
            Self.logger.error("Could not remove synced entries: \(String(describing: error), privacy: .public)")
        }
        load()
    }

    private func receive(_ message: WatchSyncMessage) {
        apply(message)
        if isInForeground {
            load()
        }
    }

    private func apply(_ message: WatchSyncMessage) {
        do {
            switch message {
            case .snapshot(var snapshot):
                // The database's own item first: clearing earlier copies
                // must never keep an emptied or reduced set in place.
                if snapshot.entries.isEmpty {
                    try WatchVaultKeychain.delete(databaseID: snapshot.databaseID)
                } else {
                    snapshot.receivedAt = .now
                    try WatchVaultKeychain.save(snapshot)
                }
                for stored in try WatchVaultKeychain.loadAll() where snapshot.supersedes(stored) {
                    try WatchVaultKeychain.delete(databaseID: stored.databaseID)
                }
            case .removed(let databaseID):
                try WatchVaultKeychain.delete(databaseID: databaseID)
            }
        } catch WatchVaultKeychain.Failure.locked {
            messagesAwaitingUnlock[message.databaseID] = message
        } catch WatchVaultKeychain.Failure.noPasscode {
            Self.logger.error("Keychain refused synced entries: no passcode")
            availability = .needsPasscode
        } catch {
            Self.logger.error("Could not store synced entries: \(String(describing: error), privacy: .public)")
        }
    }

    #if DEBUG
    private nonisolated static let screenshotDemo: WatchVaultSnapshot = {
        func entry(_ title: String, _ user: String, _ password: String, _ url: String,
                   notes: String = "", secret: String? = nil) -> WatchVaultSnapshot.Entry {
            WatchVaultSnapshot.Entry(
                id: UUID(), title: title, username: user, password: password, url: url, notes: notes,
                totp: secret.flatMap { base32($0) }.map { .init(secret: $0, algorithm: .sha1, digits: 6, period: 30) }
            )
        }
        return WatchVaultSnapshot(
            databaseID: UUID(), fileID: nil, databaseName: "Personal",
            entries: [
                entry("Garden Club", "alex.morgan", "Tulip-Rain-48!", "https://garden-club.example.com",
                      notes: "Member since spring. Next meeting: first Saturday of the month.",
                      secret: "JBSWY3DPEHPK3PXP"),
                entry("Bank (Demo)", "AT00 1234 5678", "Vault-Key-8821!", "https://bank.example.com",
                      secret: "GEZDGNBVGY3TQOJQ"),
                entry("Photo Gallery", "alexmorgan", "Lens#Sunset91", "https://photos.example.net",
                      secret: "KRSXG5CTMVRXEZLU"),
                entry("Project Board", "a.morgan", "Sprint-Board-44", "https://board.example.org",
                      secret: "MFRGGZDFMZTWQ2LK"),
                entry("Home Router", "admin", "Wifi-Castle-9341", "http://router.example.local",
                      notes: "Guest network: Morgan-Guest"),
            ]
        )
    }()

    private nonisolated static func base32(_ string: String) -> Data? {
        let alphabet = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ234567")
        var bits = 0, value = 0, out = Data()
        for char in string {
            guard let index = alphabet.firstIndex(of: char) else { return nil }
            value = ((value << 5) | index) & 0xFFFF
            bits += 5
            if bits >= 8 {
                out.append(UInt8((value >> (bits - 8)) & 0xFF))
                bits -= 8
            }
        }
        return out
    }
    #endif

    private static func hasPasscode() -> Bool {
        LAContext().canEvaluatePolicy(.deviceOwnerAuthentication, error: nil)
    }
}

extension WatchVaultStore: WCSessionDelegate {
    nonisolated func session(
        _ session: WCSession,
        activationDidCompleteWith activationState: WCSessionActivationState,
        error: Error?
    ) {
        if let error {
            Self.logger.error("Watch session activation failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
        guard let message = WatchSyncMessage(userInfo: userInfo) else { return }
        Task { @MainActor in
            self.receive(message)
        }
    }
}

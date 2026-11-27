#if os(macOS)
import AuthenticationServices
import CryptoKit
import Foundation
import Security

/// What the browser bridge needs from an open database session.
/// `DatabaseViewModel` conforms; tests supply a stub.
@MainActor
protocol BrowserBridgeVault: AnyObject {
    var isBridgeUnlocked: Bool { get }
    var bridgeDatabaseName: String { get }
    /// The entries AutoFill would offer: no recycle bin, no groups with
    /// searching off, nothing expired.
    func bridgeEntries() -> [KPEntry]
    func bridgeUsername(for entry: KPEntry) -> String
    func bridgePassword(for entry: KPEntry) -> String
    /// Using the extension is using NextPass: it restarts the auto-lock timer.
    func noteBridgeActivity()
}

/// Answers one browser-extension request (protocol v2, see
/// `BrowserBridgeCrypto`). Unauthenticated are only the two pairing steps;
/// every other request is an envelope `{v, clientId, payload, mac}` whose MAC
/// proves the sender holds the pairing secret, and every answer to it is
/// signed the same way so the extension can tell NextPass from a process
/// squatting on the port. Secrets leave only through `credentials`, for one
/// entry, while the vault is unlocked.
@MainActor
final class BrowserBridgeRequestHandler {
    struct Environment {
        var vault: @MainActor () -> BrowserBridgeVault?
        var pairings: BrowserBridgePairingStore
        /// Asks the user, in NextPass, whether to allow the named browser
        /// that shows `code` in its popup.
        var approvePairing: @MainActor (_ browserName: String, _ code: String) async -> Bool
        /// Brings NextPass forward so the user can unlock it.
        var presentForUnlock: @MainActor () -> Void
        /// Puts a password on the clipboard the way the app does (concealed,
        /// cleared after the timeout and on lock), so it never passes
        /// through the browser.
        var copyToClipboard: @MainActor (String) -> Void
        var now: @MainActor () -> Date = { .now }
    }

    static let maxSearchResults = 50
    /// Pairing prompts allowed per `pairingWindow`: a local process must not
    /// be able to bury the user in dialogs until one is clicked through.
    static let maxPairingPrompts = 3
    static let pairingWindow: TimeInterval = 5 * 60
    /// A started pairing must be confirmed within this time.
    static let pendingPairingLifetime: TimeInterval = 2 * 60
    static let maxPendingPairings = 4
    /// How far a request's timestamp may be off; nonces are remembered at
    /// least this long, so a captured request cannot be replayed.
    static let requestFreshness: TimeInterval = 60

    private struct PendingPairing {
        let clientID: String
        let secret: SymmetricKey
        let browserName: String
        let startedAt: Date
    }

    private let environment: Environment
    private var isPairingPromptShown = false
    private var recentPairingPrompts: [Date] = []
    private var pendingPairings: [PendingPairing] = []
    private var seenNonces: [String: Date] = [:]
    /// When each paired client's use was last written to its Keychain item;
    /// throttled so a popup's status polls do not write on every request.
    private var lastRecordedUse: [String: Date] = [:]
    static let useRecordingInterval: TimeInterval = 60

    init(environment: Environment) {
        self.environment = environment
    }

    func handle(_ requestData: Data) async -> Data {
        let response: [String: Any]
        if let request = try? JSONSerialization.jsonObject(with: requestData) as? [String: Any] {
            response = await handle(request)
        } else {
            response = Self.failure("badRequest")
        }
        return (try? JSONSerialization.data(withJSONObject: response)) ?? Data()
    }

    private func handle(_ request: [String: Any]) async -> [String: Any] {
        guard (request["v"] as? Int) == BrowserBridgeCrypto.protocolVersion else {
            // Version 1 sent its pairing key with every request; it is no
            // longer accepted. The extension must be updated and re-paired.
            return Self.failure("upgradeRequired")
        }
        switch request["action"] as? String {
        case "pairStart":
            return pairStart(request)
        case "pairConfirm":
            return await pairConfirm(request)
        default:
            return authenticated(request)
        }
    }

    // MARK: - Authenticated requests

    private func authenticated(_ envelope: [String: Any]) -> [String: Any] {
        guard let clientID = envelope["clientId"] as? String,
              let payloadString = envelope["payload"] as? String,
              let mac = envelope["mac"] as? String else {
            return Self.failure("badRequest")
        }
        guard let secret = environment.pairings.secret(for: clientID) else {
            return Self.failure("unpaired")
        }
        guard BrowserBridgeCrypto.isValid(mac, label: "req", message: payloadString, secret: secret),
              let payload = (try? JSONSerialization.jsonObject(with: Data(payloadString.utf8))) as? [String: Any],
              let nonce = payload["nonce"] as? String, (Data(base64Encoded: nonce)?.count ?? 0) >= 16,
              let timestamp = payload["ts"] as? Double else {
            return Self.failure("badSignature")
        }
        let now = environment.now()
        seenNonces = seenNonces.filter { now.timeIntervalSince($0.value) <= 2 * Self.requestFreshness }
        guard abs(now.timeIntervalSince1970 - timestamp / 1000) <= Self.requestFreshness,
              seenNonces[nonce] == nil else {
            return Self.failure("stale")
        }
        seenNonces[nonce] = now
        recordUse(of: clientID)

        let result = serve(payload)
        return Self.signed(result, nonce: nonce, secret: secret)
    }

    private func serve(_ request: [String: Any]) -> [String: Any] {
        switch request["action"] as? String {
        case "status":
            let vault = environment.vault()
            var status: [String: Any] = [
                "ok": true,
                "paired": true,
                "unlocked": vault?.isBridgeUnlocked == true,
            ]
            if let vault {
                status["database"] = vault.bridgeDatabaseName
            }
            return status
        case "unlock":
            environment.presentForUnlock()
            return ["ok": true]
        case "search", "credentials", "copyPassword":
            break
        default:
            return Self.failure("badRequest")
        }

        guard let vault = environment.vault(), vault.isBridgeUnlocked else {
            return Self.failure("locked")
        }
        vault.noteBridgeActivity()

        if request["action"] as? String == "search" {
            return ["ok": true, "entries": search(vault: vault, request: request)]
        }
        guard let rawID = request["entryId"] as? String,
              let entryID = UUID(uuidString: rawID),
              let entry = vault.bridgeEntries().first(where: { $0.id == entryID }) else {
            return Self.failure("notFound")
        }
        if request["action"] as? String == "copyPassword" {
            environment.copyToClipboard(vault.bridgePassword(for: entry))
            return ["ok": true]
        }
        return [
            "ok": true,
            "username": vault.bridgeUsername(for: entry),
            "password": vault.bridgePassword(for: entry),
        ]
    }

    /// `{payload, mac}`: the answer as a JSON string plus an HMAC over it,
    /// bound to the request's nonce.
    private static func signed(_ result: [String: Any], nonce: String, secret: SymmetricKey) -> [String: Any] {
        let payload = (try? JSONSerialization.data(withJSONObject: result))
            .flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
        return [
            "payload": payload,
            "mac": BrowserBridgeCrypto.mac("res|" + nonce, payload, secret: secret),
        ]
    }

    // MARK: - Pairing

    /// Step 1: the extension sends its ephemeral P-256 public key; NextPass
    /// answers with its own and keeps the derived secret pending. Nothing is
    /// shown to the user yet.
    private func pairStart(_ request: [String: Any]) -> [String: Any] {
        guard let rawKey = (request["clientPublicKey"] as? String).flatMap({ Data(base64Encoded: $0) }),
              let clientKey = try? P256.KeyAgreement.PublicKey(x963Representation: rawKey) else {
            return Self.failure("badRequest")
        }
        let now = environment.now()
        pendingPairings.removeAll { now.timeIntervalSince($0.startedAt) > Self.pendingPairingLifetime }
        guard pendingPairings.count < Self.maxPendingPairings else { return Self.failure("busy") }

        let serverKey = P256.KeyAgreement.PrivateKey()
        guard let secret = try? BrowserBridgeCrypto.pairingSecret(privateKey: serverKey, clientPublicKey: clientKey) else {
            return Self.failure("badRequest")
        }
        let clientID = BrowserBridgeCrypto.clientID(for: clientKey)
        let browserName = (request["clientName"] as? String).map { String($0.prefix(40)) } ?? "Browser"
        pendingPairings.removeAll { $0.clientID == clientID }
        pendingPairings.append(PendingPairing(clientID: clientID, secret: secret, browserName: browserName, startedAt: now))
        return [
            "ok": true,
            "clientId": clientID,
            "serverPublicKey": serverKey.publicKey.x963Representation.base64EncodedString(),
        ]
    }

    /// Step 2: the extension proves it derived the same secret; NextPass shows
    /// the code derived from it, the user compares it with the popup and
    /// allows the browser. The answer is signed, so the extension knows it
    /// paired with NextPass. One prompt at a time, a few per window.
    private func pairConfirm(_ request: [String: Any]) async -> [String: Any] {
        guard let clientID = request["clientId"] as? String,
              let proof = request["proof"] as? String,
              let nonce = request["nonce"] as? String, (Data(base64Encoded: nonce)?.count ?? 0) >= 16 else {
            return Self.failure("badRequest")
        }
        let now = environment.now()
        guard let pending = pendingPairings.first(where: {
            $0.clientID == clientID && now.timeIntervalSince($0.startedAt) <= Self.pendingPairingLifetime
        }) else {
            return Self.failure("badRequest")
        }
        guard BrowserBridgeCrypto.isValid(proof, label: "confirm", message: clientID + "|" + nonce, secret: pending.secret) else {
            pendingPairings.removeAll { $0.clientID == clientID }
            return Self.failure("badSignature")
        }
        guard isPairingPromptShown == false else { return Self.failure("busy") }
        recentPairingPrompts.removeAll { now.timeIntervalSince($0) > Self.pairingWindow }
        guard recentPairingPrompts.count < Self.maxPairingPrompts else {
            return Self.failure("tooManyAttempts")
        }

        recentPairingPrompts.append(now)
        isPairingPromptShown = true
        defer { isPairingPromptShown = false }
        pendingPairings.removeAll { $0.clientID == clientID }
        let code = BrowserBridgeCrypto.pairingCode(secret: pending.secret)
        guard await environment.approvePairing(pending.browserName, code) else {
            return Self.failure("pairingDenied")
        }
        environment.pairings.pair(clientID: clientID, secret: pending.secret, browserName: pending.browserName)
        return Self.signed(["ok": true, "paired": true], nonce: nonce, secret: pending.secret)
    }

    /// With no query, the entries matching the page; with one, every entry
    /// whose title, user name, or address contains it, page matches first.
    private func search(vault: BrowserBridgeVault, request: [String: Any]) -> [[String: Any]] {
        let entries = vault.bridgeEntries()
        let pageURL = (request["url"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        let siteMatchIDs = Set(pageURL.map { url in
            CredentialMatcher.matchedEntries(
                from: entries,
                for: [ASCredentialServiceIdentifier(identifier: url, type: .URL)]
            ).map(\.id)
        } ?? [])
        let query = (request["query"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)

        let results = entries
            .filter { entry in
                guard query.isEmpty == false else { return siteMatchIDs.contains(entry.id) }
                let username = vault.bridgeUsername(for: entry)
                return entry.title.localizedCaseInsensitiveContains(query)
                    || username.localizedCaseInsensitiveContains(query)
                    || entry.url.localizedCaseInsensitiveContains(query)
            }
            .sorted { lhs, rhs in
                let lhsMatch = siteMatchIDs.contains(lhs.id)
                let rhsMatch = siteMatchIDs.contains(rhs.id)
                if lhsMatch != rhsMatch { return lhsMatch }
                return lhs.title.localizedStandardCompare(rhs.title) == .orderedAscending
            }
            .prefix(Self.maxSearchResults)

        return results.map { entry in
            [
                "id": entry.id.uuidString,
                "title": entry.title,
                "username": vault.bridgeUsername(for: entry),
                "url": entry.url,
                "siteMatch": siteMatchIDs.contains(entry.id),
            ]
        }
    }

    private func recordUse(of clientKey: String) {
        let now = environment.now()
        if let last = lastRecordedUse[clientKey], now.timeIntervalSince(last) < Self.useRecordingInterval { return }
        lastRecordedUse[clientKey] = now
        environment.pairings.recordUse(of: clientKey, at: now)
    }

    private static func failure(_ error: String) -> [String: Any] {
        ["ok": false, "error": error]
    }
}

/// Browser extensions the user approved: one Keychain item per pairing,
/// whose account is the client ID (hex SHA-256 of the extension's public key)
/// and whose data is the 32-byte pairing secret from ECDH. In the Keychain,
/// not the app's preferences: any process running as the user can edit the
/// preferences file, but none outside this team can read or add items in
/// NextPass's access group, so nothing can approve itself behind the user's
/// back or learn a secret. Items from protocol v1 (a hashed key, no secret)
/// are ignored and removed.
final class BrowserBridgePairingStore: @unchecked Sendable {
    static let defaultService = "at.kw.nextpass.browser-pairing"
    static let didChangeNotification = Notification.Name("KeeForge.browserPairingsDidChange")

    private let service: String

    init(service: String = defaultService) {
        self.service = service
    }

    func secret(for clientID: String) -> SymmetricKey? {
        guard Self.isWellFormed(clientID) else { return nil }
        var query = baseQuery
        query[kSecAttrAccount as String] = clientID
        query[kSecReturnData as String] = true
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data, data.count == 32 else {
            return nil
        }
        return SymmetricKey(data: data)
    }

    func isPaired(_ clientID: String) -> Bool {
        secret(for: clientID) != nil
    }

    /// A browser re-pairs after every restart (its secret lives only in the
    /// browser's session storage), so an older pairing under the same browser
    /// name is replaced rather than piling up.
    func pair(clientID: String, secret: SymmetricKey, browserName: String) {
        for old in pairings where old.browserName == browserName { remove(old, notify: false) }
        var item = baseQuery
        item[kSecAttrAccount as String] = clientID
        item[kSecAttrLabel as String] = browserName
        item[kSecValueData as String] = secret.withUnsafeBytes { Data($0) }
        item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        SecItemAdd(item as CFDictionary, nil)
        NotificationCenter.default.post(name: Self.didChangeNotification, object: nil)
    }

    struct Pairing: Identifiable, Equatable {
        /// The client ID, which is also the item's account.
        let id: String
        let browserName: String
        let pairedAt: Date
        let lastUsedAt: Date?

        /// Also shown at the bottom of the extension's popup, which hashes
        /// its own public key the same way, so the user can tell pairings apart.
        var shortID: String { String(id.prefix(4)).uppercased() }
    }

    /// Oldest first. Leftover v1 items (no secret) are dropped on the way.
    var pairings: [Pairing] {
        var query = baseQuery
        query[kSecMatchLimit as String] = kSecMatchLimitAll
        query[kSecReturnAttributes as String] = true
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let items = result as? [[String: Any]] else {
            return []
        }
        return items.compactMap { item -> Pairing? in
            guard let account = item[kSecAttrAccount as String] as? String else { return nil }
            guard secret(for: account) != nil else {
                var legacy = baseQuery
                legacy[kSecAttrAccount as String] = account
                SecItemDelete(legacy as CFDictionary)
                return nil
            }
            return Pairing(
                id: account,
                browserName: item[kSecAttrLabel as String] as? String ?? "",
                pairedAt: item[kSecAttrCreationDate as String] as? Date ?? .distantPast,
                lastUsedAt: (item[kSecAttrGeneric as String] as? Data)
                    .flatMap { String(data: $0, encoding: .utf8) }
                    .flatMap(TimeInterval.init)
                    .map(Date.init(timeIntervalSinceReferenceDate:))
            )
        }
        .sorted { $0.pairedAt < $1.pairedAt }
    }

    func recordUse(of clientID: String, at date: Date) {
        var query = baseQuery
        query[kSecAttrAccount as String] = clientID
        let update = [kSecAttrGeneric as String: Data(String(date.timeIntervalSinceReferenceDate).utf8)]
        guard SecItemUpdate(query as CFDictionary, update as CFDictionary) == errSecSuccess else { return }
        NotificationCenter.default.post(name: Self.didChangeNotification, object: nil)
    }

    func remove(_ pairing: Pairing) {
        remove(pairing, notify: true)
    }

    private func remove(_ pairing: Pairing, notify: Bool) {
        var query = baseQuery
        query[kSecAttrAccount as String] = pairing.id
        SecItemDelete(query as CFDictionary)
        if notify { NotificationCenter.default.post(name: Self.didChangeNotification, object: nil) }
    }

    func removeAll() {
        SecItemDelete(baseQuery as CFDictionary)
    }

    /// 64 lowercase hex digits.
    static func isWellFormed(_ clientID: String) -> Bool {
        clientID.count == 64 && clientID.allSatisfy { $0.isHexDigit && !$0.isUppercase }
    }

    private var baseQuery: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecUseDataProtectionKeychain as String: true,
        ]
    }
}

extension DatabaseViewModel: BrowserBridgeVault {
    var isBridgeUnlocked: Bool {
        if case .unlocked = state { return true }
        return false
    }

    var bridgeDatabaseName: String { databaseDisplayName }

    func bridgeEntries() -> [KPEntry] {
        currentRootGroup.map(Self.credentialStoreEntries(from:)) ?? []
    }

    func bridgeUsername(for entry: KPEntry) -> String {
        resolvingFieldReferences(entry.username)
    }

    func bridgePassword(for entry: KPEntry) -> String {
        resolvedPassword(for: entry)
    }

    func noteBridgeActivity() {
        resetInactivityTimer()
    }
}
#endif

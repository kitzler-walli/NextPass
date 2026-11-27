#if os(macOS)
import CryptoKit
import XCTest
@testable import KeeForge

@MainActor
final class BrowserBridgeTests: XCTestCase {
    /// A Keychain service of its own per test, so tests never touch the
    /// app's real pairings.
    private var pairings: BrowserBridgePairingStore!

    override func setUp() {
        super.setUp()
        pairings = BrowserBridgePairingStore(service: "at.kw.nextpass.browser-pairing.tests.\(UUID().uuidString)")
    }

    override func tearDown() {
        pairings.removeAll()
        super.tearDown()
    }

    // MARK: - Protocol v2

    func testVersionOneRequestsAreRefused() async throws {
        let handler = makeHandler(vault: StubVault(entries: []))
        let legacy = try await raw(handler, [
            "action": "status",
            "clientKey": Data(repeating: 7, count: 32).base64EncodedString(),
        ])
        XCTAssertEqual(legacy["error"] as? String, "upgradeRequired")
    }

    func testUnknownClientIsUnpairedAndLearnsNothing() async throws {
        let handler = makeHandler(vault: StubVault(entries: [entry(title: "Example", username: "alice", url: "https://example.com")]))
        let client = TestClient()
        client.adoptUnpairedIdentity()

        let status = try await client.request(handler, ["action": "status"])
        XCTAssertEqual(status.error, "unpaired")
        XCTAssertNil(status.verified, "An unpaired answer carries no data and no signature")
    }

    func testPairingAgreesOnASecretAndShowsTheSameCodeOnBothSides() async throws {
        var shownCode: String?
        let handler = makeHandler(vault: StubVault(entries: []), approve: { code in shownCode = code; return true })
        let client = TestClient()

        let paired = try await client.pair(handler)

        XCTAssertTrue(paired)
        XCTAssertEqual(shownCode, client.expectedCode, "NextPass's dialog shows the code the popup derived")
        XCTAssertTrue(pairings.isPaired(client.clientID))
        let status = try await client.request(handler, ["action": "status"])
        XCTAssertEqual(status.verified?["paired"] as? Bool, true)
    }

    func testThePairingSecretNeverTravels() async throws {
        let handler = makeHandler(vault: StubVault(entries: [entry(title: "Example", username: "alice", url: "https://example.com")]))
        let client = TestClient()
        _ = try await client.pair(handler)
        _ = try await client.request(handler, ["action": "search", "query": "Example"])

        let secretBase64 = client.secret!.withUnsafeBytes { Data($0) }.base64EncodedString()
        for message in client.sentMessages {
            XCTAssertFalse(message.contains(secretBase64), "No request may contain the secret")
        }
    }

    func testDeniedPairingStaysUnpaired() async throws {
        let handler = makeHandler(vault: StubVault(entries: []), approve: { _ in false })
        let client = TestClient()

        let paired = try await client.pair(handler)

        XCTAssertFalse(paired)
        XCTAssertEqual(client.lastError, "pairingDenied")
        XCTAssertFalse(pairings.isPaired(client.clientID))
    }

    func testPairingConfirmationWithAWrongProofIsRejectedWithoutAPrompt() async throws {
        var prompts = 0
        let handler = makeHandler(vault: StubVault(entries: []), approve: { _ in prompts += 1; return true })
        let client = TestClient()

        let paired = try await client.pair(handler, tamperProof: true)

        XCTAssertFalse(paired)
        XCTAssertEqual(client.lastError, "badSignature")
        XCTAssertEqual(prompts, 0)
    }

    func testForgedRequestMACIsRejected() async throws {
        let handler = makeHandler(vault: StubVault(entries: [entry(title: "Example", username: "alice", url: "https://example.com")], password: "s3cret"))
        let client = TestClient()
        _ = try await client.pair(handler)

        let forged = try await client.request(handler, ["action": "search", "query": ""], forgeMAC: true)

        XCTAssertEqual(forged.error, "badSignature")
    }

    func testReplayedRequestIsRejected() async throws {
        let handler = makeHandler(vault: StubVault(entries: []))
        let client = TestClient()
        _ = try await client.pair(handler)

        let envelope = try client.envelope(["action": "status"])
        let first = try await raw(handler, envelope)
        let replay = try await raw(handler, envelope)

        XCTAssertNotNil(first["payload"])
        XCTAssertEqual(replay["error"] as? String, "stale")
    }

    func testStaleTimestampIsRejected() async throws {
        let handler = makeHandler(vault: StubVault(entries: []))
        let client = TestClient()
        _ = try await client.pair(handler)

        let old = try await client.request(
            handler, ["action": "status"],
            timestamp: Date().addingTimeInterval(-(BrowserBridgeRequestHandler.requestFreshness + 5))
        )
        XCTAssertEqual(old.error, "stale")
    }

    func testAnswersAreSignedSoAnImpostorCannotForgeThem() async throws {
        let handler = makeHandler(vault: StubVault(entries: []))
        let client = TestClient()
        _ = try await client.pair(handler)

        let status = try await client.request(handler, ["action": "status"])
        XCTAssertNotNil(status.verified, "NextPass's answer verifies against the shared secret")

        let impostor = SymmetricKey(size: .bits256)
        let fake = #"{"ok":true,"paired":true,"unlocked":true}"#
        let fakeMAC = BrowserBridgeCrypto.mac("res|" + status.nonce, fake, secret: impostor)
        XCTAssertFalse(BrowserBridgeCrypto.isValid(fakeMAC, label: "res|" + status.nonce, message: fake, secret: client.secret!))
    }

    func testRepairingTheSameBrowserReplacesTheOldPairing() async throws {
        let handler = makeHandler(vault: StubVault(entries: []))
        let first = TestClient(name: "Brave")
        let second = TestClient(name: "Brave")
        _ = try await first.pair(handler)
        _ = try await second.pair(handler)

        XCTAssertEqual(pairings.pairings.count, 1)
        XCTAssertFalse(pairings.isPaired(first.clientID))
        XCTAssertTrue(pairings.isPaired(second.clientID))
    }

    func testPairingsAreListedByBrowserAndRemovedOneAtATime() async throws {
        let handler = makeHandler(vault: StubVault(entries: []))
        let brave = TestClient(name: "Brave")
        let chrome = TestClient(name: "Chrome")
        _ = try await brave.pair(handler)
        _ = try await chrome.pair(handler)

        XCTAssertEqual(Set(pairings.pairings.map(\.browserName)), ["Brave", "Chrome"])
        let bravePairing = try XCTUnwrap(pairings.pairings.first { $0.browserName == "Brave" })
        pairings.remove(bravePairing)

        XCTAssertFalse(pairings.isPaired(brave.clientID))
        XCTAssertTrue(pairings.isPaired(chrome.clientID))
    }

    func testPairedRequestsRecordLastUseAtMostOncePerInterval() async throws {
        var now = Date()
        let handler = makeHandler(vault: StubVault(entries: []), now: { now })
        let client = TestClient()
        _ = try await client.pair(handler)
        XCTAssertNil(pairings.pairings.first?.lastUsedAt)

        _ = try await client.request(handler, ["action": "status"], timestamp: now)
        let recorded = try XCTUnwrap(pairings.pairings.first?.lastUsedAt)

        now += BrowserBridgeRequestHandler.useRecordingInterval / 2
        _ = try await client.request(handler, ["action": "status"], timestamp: now)
        XCTAssertEqual(pairings.pairings.first?.lastUsedAt, recorded)

        now += BrowserBridgeRequestHandler.useRecordingInterval
        _ = try await client.request(handler, ["action": "status"], timestamp: now)
        XCTAssertNotEqual(pairings.pairings.first?.lastUsedAt, recorded)
    }

    func testShortIDIsTheStartOfTheClientID() async throws {
        let handler = makeHandler(vault: StubVault(entries: []))
        let client = TestClient()
        _ = try await client.pair(handler)
        let pairing = try XCTUnwrap(pairings.pairings.first)
        XCTAssertEqual(pairing.shortID, String(client.clientID.prefix(4)).uppercased())
    }

    /// While one approval dialog is up, another request cannot stack a second.
    func testOnlyOnePairingPromptAtATime() async throws {
        let gate = PromptGate()
        let handler = BrowserBridgeRequestHandler(
            environment: BrowserBridgeRequestHandler.Environment(
                vault: { nil },
                pairings: pairings,
                approvePairing: { _, _ in await gate.wait() },
                presentForUnlock: {},
                copyToClipboard: { _ in }
            )
        )
        let firstClient = TestClient(name: "Brave")
        let secondClient = TestClient(name: "Chrome")

        let first = Task { @MainActor in try await firstClient.pair(handler) }
        await gate.waitUntilWaiting()
        let secondPaired = try await secondClient.pair(handler)
        gate.release(approving: true)

        XCTAssertFalse(secondPaired)
        XCTAssertEqual(secondClient.lastError, "busy")
        let firstPaired = try await first.value
        XCTAssertTrue(firstPaired)
    }

    func testPairingPromptsAreRateLimited() async throws {
        var now = Date(timeIntervalSince1970: 1_000)
        let handler = BrowserBridgeRequestHandler(
            environment: BrowserBridgeRequestHandler.Environment(
                vault: { nil },
                pairings: pairings,
                approvePairing: { _, _ in false },
                presentForUnlock: {},
                copyToClipboard: { _ in },
                now: { now }
            )
        )

        for _ in 0..<BrowserBridgeRequestHandler.maxPairingPrompts {
            let client = TestClient()
            _ = try await client.pair(handler)
            XCTAssertEqual(client.lastError, "pairingDenied")
        }
        let limited = TestClient()
        _ = try await limited.pair(handler)
        XCTAssertEqual(limited.lastError, "tooManyAttempts")

        now += BrowserBridgeRequestHandler.pairingWindow + 1
        let later = TestClient()
        _ = try await later.pair(handler)
        XCTAssertEqual(later.lastError, "pairingDenied", "The limit lifts once the window has passed")
    }

    /// Searching and filling count as using NextPass, so the auto-lock timer
    /// does not run out underneath an active browser session.
    func testServedRequestsRestartTheAutoLockTimer() async throws {
        let vault = StubVault(entries: [])
        let handler = makeHandler(vault: vault)
        let client = TestClient()
        _ = try await client.pair(handler)

        _ = try await client.request(handler, ["action": "status"])
        _ = try await client.request(handler, ["action": "search", "query": "x"])

        XCTAssertEqual(vault.activityCount, 1, "Only a served vault request counts, not a status poll")
    }

    func testLockedVaultGivesNothingAway() async throws {
        let vault = StubVault(entries: [entry(title: "Example", username: "alice", url: "https://example.com")])
        vault.isBridgeUnlocked = false
        let handler = makeHandler(vault: vault)
        let client = TestClient()
        _ = try await client.pair(handler)

        let search = try await client.request(handler, ["action": "search", "query": ""])

        XCTAssertEqual(search.verified?["error"] as? String, "locked")
    }

    func testSearchListsSiteMatchesFirstAndQueriesTheWholeVault() async throws {
        let site = entry(title: "Zeta Login", username: "alice", url: "https://example.com")
        let other = entry(title: "Alpha", username: "alice", url: "https://other.test")
        let handler = makeHandler(vault: StubVault(entries: [other, site]))
        let client = TestClient()
        _ = try await client.pair(handler)

        let forPage = try await client.request(handler, ["action": "search", "query": "", "url": "https://www.example.com/login"])
        let pageIDs = (forPage.verified?["entries"] as? [[String: Any]])?.compactMap { $0["id"] as? String }
        XCTAssertEqual(pageIDs, [site.id.uuidString])

        let queried = try await client.request(handler, ["action": "search", "query": "alice", "url": "https://www.example.com/login"])
        let queriedIDs = (queried.verified?["entries"] as? [[String: Any]])?.compactMap { $0["id"] as? String }
        XCTAssertEqual(queriedIDs, [site.id.uuidString, other.id.uuidString], "Site matches lead a query's results")
    }

    func testCredentialsAreReturnedForOneEntry() async throws {
        let target = entry(title: "Example", username: "alice", url: "https://example.com")
        let handler = makeHandler(vault: StubVault(entries: [target], password: "s3cret"))
        let client = TestClient()
        _ = try await client.pair(handler)

        let credentials = try await client.request(handler, ["action": "credentials", "entryId": target.id.uuidString])
        let missing = try await client.request(handler, ["action": "credentials", "entryId": UUID().uuidString])

        XCTAssertEqual(credentials.verified?["username"] as? String, "alice")
        XCTAssertEqual(credentials.verified?["password"] as? String, "s3cret")
        XCTAssertEqual(missing.verified?["error"] as? String, "notFound")
    }

    /// The password goes to the app's clipboard, not back to the browser.
    func testCopyPasswordUsesTheAppClipboardAndReturnsNoSecret() async throws {
        let target = entry(title: "Example", username: "alice", url: "https://example.com")
        var copied: [String] = []
        let handler = makeHandler(vault: StubVault(entries: [target], password: "s3cret"), copied: { copied.append($0) })
        let client = TestClient()
        client.adoptUnpairedIdentity()

        let unpaired = try await client.request(handler, ["action": "copyPassword", "entryId": target.id.uuidString])
        let paired = TestClient()
        _ = try await paired.pair(handler)
        let response = try await paired.request(handler, ["action": "copyPassword", "entryId": target.id.uuidString])

        XCTAssertEqual(unpaired.error, "unpaired")
        XCTAssertEqual(copied, ["s3cret"])
        XCTAssertEqual(response.verified?["ok"] as? Bool, true)
        XCTAssertNil(response.verified?["password"])
    }

    func testHTTPRequestParsingWaitsForTheWholeBodyAndReadsTheOrigin() {
        let body = #"{"action":"status"}"#
        let head = "POST / HTTP/1.1\r\nHost: 127.0.0.1:19735\r\nOrigin: chrome-extension://abc\r\nContent-Length: \(body.utf8.count)\r\n\r\n"

        XCTAssertEqual(BrowserBridgeHTTP.parse(Data(head.utf8)), .incomplete)
        XCTAssertEqual(
            BrowserBridgeHTTP.parse(Data((head + body).utf8)),
            .complete(BrowserBridgeHTTP.Request(
                method: "POST",
                headers: ["host": "127.0.0.1:19735", "origin": "chrome-extension://abc", "content-length": "\(body.utf8.count)"],
                body: Data(body.utf8)
            ))
        )
    }

    func testMalformedAndOversizedRequestsAreInvalid() {
        XCTAssertEqual(BrowserBridgeHTTP.parse(Data("GARBAGE\r\n\r\n".utf8)), .invalid)
        XCTAssertEqual(BrowserBridgeHTTP.parse(Data(count: BrowserBridgeHTTP.maxRequestBytes + 1)), .invalid)
    }

    // MARK: - Helpers

    private func makeHandler(
        vault: StubVault?,
        approve: @escaping @MainActor (String) -> Bool = { _ in true },
        copied: @escaping @MainActor (String) -> Void = { _ in },
        now: @escaping @MainActor () -> Date = { .now }
    ) -> BrowserBridgeRequestHandler {
        BrowserBridgeRequestHandler(
            environment: BrowserBridgeRequestHandler.Environment(
                vault: { vault },
                pairings: pairings,
                approvePairing: { _, code in approve(code) },
                presentForUnlock: {},
                copyToClipboard: copied,
                now: now
            )
        )
    }

    private func raw(_ handler: BrowserBridgeRequestHandler, _ request: [String: Any]) async throws -> [String: Any] {
        let data = try JSONSerialization.data(withJSONObject: request)
        let response = await handler.handle(data)
        return try XCTUnwrap(JSONSerialization.jsonObject(with: response) as? [String: Any])
    }

    private func entry(title: String, username: String, url: String) -> KPEntry {
        KPEntry(title: title, username: username, url: url)
    }

    /// What the extension does, in Swift: pairs via ECDH and signs requests.
    @MainActor
    private final class TestClient {
        struct Answer {
            /// The answer's payload, present only when its MAC verified.
            let verified: [String: Any]?
            let error: String?
            let nonce: String
        }

        let name: String
        private let privateKey = P256.KeyAgreement.PrivateKey()
        private(set) var clientID = ""
        private(set) var secret: SymmetricKey?
        private(set) var expectedCode: String?
        private(set) var lastError: String?
        private(set) var sentMessages: [String] = []

        init(name: String = "Brave") {
            self.name = name
        }

        func adoptUnpairedIdentity() {
            clientID = BrowserBridgeCrypto.clientID(for: privateKey.publicKey)
            secret = SymmetricKey(size: .bits256)
        }

        func pair(_ handler: BrowserBridgeRequestHandler, tamperProof: Bool = false) async throws -> Bool {
            let start = try await send(handler, [
                "v": 2,
                "action": "pairStart",
                "clientName": name,
                "clientPublicKey": privateKey.publicKey.x963Representation.base64EncodedString(),
            ])
            guard start["ok"] as? Bool == true,
                  let serverRaw = (start["serverPublicKey"] as? String).flatMap({ Data(base64Encoded: $0) }) else {
                lastError = start["error"] as? String
                return false
            }
            let serverKey = try P256.KeyAgreement.PublicKey(x963Representation: serverRaw)
            let shared = try privateKey.sharedSecretFromKeyAgreement(with: serverKey)
            let secret = shared.hkdfDerivedSymmetricKey(
                using: SHA256.self,
                salt: privateKey.publicKey.x963Representation + serverRaw,
                sharedInfo: BrowserBridgeCrypto.hkdfInfo,
                outputByteCount: 32
            )
            clientID = BrowserBridgeCrypto.clientID(for: privateKey.publicKey)
            XCTAssertEqual(start["clientId"] as? String, clientID)
            expectedCode = BrowserBridgeCrypto.pairingCode(secret: secret)
            let nonce = Data((0..<16).map { _ in UInt8.random(in: 0...255) }).base64EncodedString()
            let proofKey = tamperProof ? SymmetricKey(size: .bits256) : secret
            let confirm = try await send(handler, [
                "v": 2,
                "action": "pairConfirm",
                "clientId": clientID,
                "nonce": nonce,
                "proof": BrowserBridgeCrypto.mac("confirm", clientID + "|" + nonce, secret: proofKey),
            ])
            guard let payload = confirm["payload"] as? String, let mac = confirm["mac"] as? String,
                  BrowserBridgeCrypto.isValid(mac, label: "res|" + nonce, message: payload, secret: secret) else {
                lastError = confirm["error"] as? String
                return false
            }
            self.secret = secret
            return true
        }

        func envelope(_ message: [String: Any], timestamp: Date = Date()) throws -> [String: Any] {
            var payload = message
            payload["nonce"] = Data((0..<16).map { _ in UInt8.random(in: 0...255) }).base64EncodedString()
            payload["ts"] = timestamp.timeIntervalSince1970 * 1000
            let payloadString = String(data: try JSONSerialization.data(withJSONObject: payload), encoding: .utf8)!
            return [
                "v": 2,
                "clientId": clientID,
                "payload": payloadString,
                "mac": BrowserBridgeCrypto.mac("req", payloadString, secret: secret!),
            ]
        }

        func request(
            _ handler: BrowserBridgeRequestHandler,
            _ message: [String: Any],
            timestamp: Date = Date(),
            forgeMAC: Bool = false
        ) async throws -> Answer {
            var envelope = try envelope(message, timestamp: timestamp)
            if forgeMAC {
                envelope["mac"] = BrowserBridgeCrypto.mac("req", envelope["payload"] as! String, secret: SymmetricKey(size: .bits256))
            }
            let nonce = ((try? JSONSerialization.jsonObject(with: Data((envelope["payload"] as! String).utf8))) as? [String: Any])?["nonce"] as? String ?? ""
            let response = try await send(handler, envelope)
            guard let payload = response["payload"] as? String, let mac = response["mac"] as? String,
                  BrowserBridgeCrypto.isValid(mac, label: "res|" + nonce, message: payload, secret: secret!) else {
                return Answer(verified: nil, error: response["error"] as? String, nonce: nonce)
            }
            let verified = (try? JSONSerialization.jsonObject(with: Data(payload.utf8))) as? [String: Any]
            return Answer(verified: verified, error: verified?["error"] as? String, nonce: nonce)
        }

        private func send(_ handler: BrowserBridgeRequestHandler, _ request: [String: Any]) async throws -> [String: Any] {
            let data = try JSONSerialization.data(withJSONObject: request)
            sentMessages.append(String(data: data, encoding: .utf8) ?? "")
            let response = await handler.handle(data)
            return try XCTUnwrap(JSONSerialization.jsonObject(with: response) as? [String: Any])
        }
    }

    /// Holds a pairing prompt open until the test releases it.
    @MainActor
    private final class PromptGate {
        private var continuation: CheckedContinuation<Bool, Never>?

        func wait() async -> Bool {
            await withCheckedContinuation { continuation = $0 }
        }

        func waitUntilWaiting() async {
            while continuation == nil { await Task.yield() }
        }

        func release(approving: Bool) {
            continuation?.resume(returning: approving)
            continuation = nil
        }
    }

    private final class StubVault: BrowserBridgeVault {
        var isBridgeUnlocked = true
        let bridgeDatabaseName = "Personal"
        let entries: [KPEntry]
        let password: String

        init(entries: [KPEntry], password: String = "") {
            self.entries = entries
            self.password = password
        }

        func bridgeEntries() -> [KPEntry] { entries }
        func bridgeUsername(for entry: KPEntry) -> String { entry.username }
        func bridgePassword(for entry: KPEntry) -> String { password }
        private(set) var activityCount = 0
        func noteBridgeActivity() { activityCount += 1 }
    }
}
#endif

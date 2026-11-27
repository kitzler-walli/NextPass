#if os(macOS)
import CryptoKit
import Foundation

/// Protocol v2 of the browser bridge: the extension and NextPass agree on a
/// pairing secret with ECDH (P-256) once, and from then on every request and
/// every answer carries an HMAC-SHA256 over its exact bytes, keyed by that
/// secret. The secret itself never crosses the loopback connection, so a
/// process that squats the port while NextPass is not running learns nothing
/// it could replay to the real app, and the extension only trusts answers
/// that prove knowledge of the secret.
///
/// Mirrored in `BrowserExtension/popup.js` (WebCrypto). Both sides must agree
/// byte for byte on the labels below.
enum BrowserBridgeCrypto {
    static let protocolVersion = 2
    static let hkdfInfo = Data("NextPass browser bridge v2".utf8)

    /// HKDF-SHA256 over the raw ECDH shared secret (the x coordinate), salted
    /// with both public keys (uncompressed X9.63, client first).
    static func pairingSecret(
        privateKey: P256.KeyAgreement.PrivateKey,
        clientPublicKey: P256.KeyAgreement.PublicKey
    ) throws -> SymmetricKey {
        let shared = try privateKey.sharedSecretFromKeyAgreement(with: clientPublicKey)
        let salt = clientPublicKey.x963Representation + privateKey.publicKey.x963Representation
        return shared.hkdfDerivedSymmetricKey(
            using: SHA256.self,
            salt: salt,
            sharedInfo: hkdfInfo,
            outputByteCount: 32
        )
    }

    /// The stable identifier of a pairing: hex SHA-256 of the client's public
    /// key. Its first four digits are the ID shown in the popup and Settings.
    static func clientID(for clientPublicKey: P256.KeyAgreement.PublicKey) -> String {
        hex(SHA256.hash(data: clientPublicKey.x963Representation))
    }

    /// The 6-digit code both the popup and NextPass's approval dialog show.
    /// Derived from the secret, so it only matches when both ends computed
    /// the same one — a third party in the middle would produce another code.
    static func pairingCode(secret: SymmetricKey) -> String {
        let tag = Data(HMAC<SHA256>.authenticationCode(for: Data("nextpass-pairing-code".utf8), using: secret))
        let value = tag.prefix(4).reduce(UInt32(0)) { ($0 << 8) | UInt32($1) }
        return String(format: "%06u", value % 1_000_000)
    }

    static func mac(_ label: String, _ message: String, secret: SymmetricKey) -> String {
        let tag = HMAC<SHA256>.authenticationCode(for: Data((label + "|" + message).utf8), using: secret)
        return Data(tag).base64EncodedString()
    }

    /// Constant-time comparison through CryptoKit.
    static func isValid(_ base64MAC: String, label: String, message: String, secret: SymmetricKey) -> Bool {
        guard let tag = Data(base64Encoded: base64MAC) else { return false }
        return HMAC<SHA256>.isValidAuthenticationCode(
            tag,
            authenticating: Data((label + "|" + message).utf8),
            using: secret
        )
    }

    static func hex<D: Sequence>(_ bytes: D) -> String where D.Element == UInt8 {
        bytes.map { String(format: "%02x", $0) }.joined()
    }
}
#endif

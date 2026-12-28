# Security Services

This folder holds device-security integrations and secret-handling helpers outside the core models.

## Main Files

- `BiometricService.swift` wraps LocalAuthentication flows used by the app and AutoFill.
- `KeychainService.swift` stores composite keys with biometric access control, shared with the extension via the keychain access group (see the invariant below).
- `PasskeyCrypto.swift` handles passkey-related crypto helpers used by the extension flow: PEM key handling and assertion signing, plus registration support — ES256 key/credential-ID generation, attested authenticator data (COSE key, `aaguid` = KeeForge's stable product AAGUID `FF55D8C0-F4FB-4016-9FDD-56DBBD251802`), and the "none"-format WebAuthn attestation object via a minimal private CBOR encoder.
- `ScreenProtectionService.swift` holds both platform implementations behind `#if os(iOS)`/`#else`: iOS shields the app switcher (the window is armed transparent on scene deactivation, because one first shown in the background misses the snapshot) and reacts to screen capture; macOS layers a resign-active cover with best-effort `NSWindow.sharingType` capture blocking through a single choke point (see `../../../docs/macos-security-notes.md`).
- `SecureRandom.swift` wraps `SecRandomCopyBytes` for throwing secure-random `Data` generation; on both AutoFill allow-lists in `../../../project.yml` (dual-list rule in `../README.md`).

## Require Master Password

- `QuickUnlockPolicy.swift` (also in both AutoFill allow-lists) enforces `SettingsService.quickUnlockPasswordInterval`: Always, Every 14 Days, Every 30 Days, Never (the default, so nothing changes until the user picks one). The setting and the per-database date of the last master-key entry live in App Group defaults, so the app and AutoFill agree. A password unlock (or a master-key change) restarts the interval; a biometric unlock only starts it for a key saved before the interval existed. A due key is never used: `canUseBiometrics` (app and AutoFill) reads false, and the biometric unlock paths call `expireIfDue`, which deletes the Keychain item. With Always no unlock stores a key and `expireDueKeys()` (run when the setting changes) deletes the saved ones. Removing a database drops its date.

## Secret Access Gate

- `SecretAccessGate.swift` is the device-owner gate in front of revealing or copying a protected value; each `DatabaseViewModel` owns one (`secretAccess`). `SettingsService.authenticationGracePeriod` (Always Ask by default on every platform; 30 seconds, 1 minute, 5 minutes, Never Ask) says how long a successful unlock or prompt keeps it open. The grant is in memory, on a monotonic clock, and ends on `lock()`, every `lockRequest` (also one unsaved work defers), the start of an unlock (`beginAuthentication()`; the unlock grants only through `noteSuccessfulAuthentication(since:)`, so one the gate was invalidated behind opens nothing), a failed or cancelled prompt, and leaving the app on iOS. A tighter setting caps the grant for good; whoever writes the setting calls `SecretAccessGate.gracePeriodSettingDidChange()` afterwards.
- Reveal and copy sites ask the gate, never `BiometricService` directly: the detail and history rows get it through `\.secretAccessGate` in the environment (`SecretAccess.requiresAuthentication` / `.authenticate` fall back to a plain prompt outside a session), the editor and `EntryRowCopyActions` through the view model. Not behind the grace period, on purpose: changing the master key, Continue Editing's prompt aside from refreshing the grant, AutoFill, and Mac Auto-Type, which always follow their own rules.

## Change Carefully

- Keychain account naming, access-group behavior, biometric prompts, and screen-protection defaults all have user-visible security consequences.
- Access-group ordering invariant: `KeychainService` never sets `kSecAttrAccessGroup`, so its items land in the FIRST keychain access group listed in the calling target's entitlements. App/extension sharing therefore depends on `at.kw.nextpass.sharedkeychain` staying first in every entitlements file — ahead of `com.microsoft.adalcache` in the iOS app, the only target that currently lists a second group. Reordering any `keychain-access-groups` array strands the shared composite keys, so the invariant holds for the Mac entitlements too even though they list one group today. Also noted in comments in `../../../AutoFillExtension/AutoFillExtensionMac.entitlements` and `../../../KeeForgeMac/KeeForgeMac.entitlements`.

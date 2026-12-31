import SwiftUI

/// The Copy Username / Copy Password / Copy Verification Code items every
/// entry row's context menu offers. Shared by the iOS group list, the entry list behind search and the
/// tag browser, and the macOS rows, so the wording, the device-owner gate, and
/// the accessibility identifiers cannot drift per shell.
struct EntryRowCopyActions: View {
    let entry: KPEntry
    let viewModel: DatabaseViewModel

    var body: some View {
        if entry.username.isEmpty == false {
            Button("Copy Username") {
                Self.copyUsername(of: entry, viewModel: viewModel)
            }
            .accessibilityIdentifier("entry-row.copy-username-context")
        }

        if entry.hasPassword, viewModel.sessionKey != nil {
            Button("Copy Password") {
                Self.copyPassword(of: entry, viewModel: viewModel)
            }
            .accessibilityIdentifier("entry-row.copy-password-context")
        }

        if entry.hasTOTP, viewModel.sessionKey != nil {
            Button("Copy Verification Code") {
                Self.copyVerificationCode(of: entry, viewModel: viewModel)
            }
            .accessibilityIdentifier("entry-row.copy-verification-code-context")
        }

        #if os(macOS) && KEEFORGE_AUTO_TYPE
        AutoTypeEntryAction(entryID: entry.id, viewModel: viewModel, placement: .contextMenu)
        #endif
    }

    static func copyUsername(of entry: KPEntry, viewModel: DatabaseViewModel) {
        ClipboardService.copy(viewModel.resolvingFieldReferences(entry.username))
        viewModel.recordEntryCopy(.username, entryID: entry.id)
        HapticService.success()
    }

    /// The one password-copy path: this menu, the macOS Copy Password command,
    /// and ⌘C in a macOS entry list. Same device-owner gate as the detail
    /// view's copy button — biometrics when available, passcode / login
    /// password / Apple Watch otherwise, skipped when the user turned the
    /// setting off, inside the authentication grace period, or when the device
    /// has no protection.
    static func copyPassword(of entry: KPEntry, viewModel: DatabaseViewModel) {
        guard entry.hasPassword, viewModel.sessionKey != nil else { return }
        guard SettingsService.requireAuthenticationToCopyPasswords,
              viewModel.secretAccess.requiresAuthentication else {
            performPasswordCopy(of: entry, viewModel: viewModel)
            return
        }

        Task { @MainActor in
            do {
                try await viewModel.secretAccess.authenticate(reason: String(localized: "Copy password"))
            } catch {
                return
            }
            performPasswordCopy(of: entry, viewModel: viewModel)
        }
    }

    /// This menu, the macOS Copy Verification Code command (⇧⌘T) and its ⌘T
    /// alias. Not behind the device-owner gate, matching the detail view's code row: the
    /// code expires on its own.
    static func copyVerificationCode(of entry: KPEntry, viewModel: DatabaseViewModel) {
        guard let config = entry.totpConfig, let sessionKey = viewModel.sessionKey else { return }
        ClipboardService.copy(TOTPGenerator.generateCode(config: config, sessionKey: sessionKey))
        viewModel.recordEntryCopy(.verificationCode, entryID: entry.id)
        HapticService.success()
    }

    private static func performPasswordCopy(of entry: KPEntry, viewModel: DatabaseViewModel) {
        ClipboardService.copy(viewModel.resolvedPassword(for: entry))
        viewModel.recordEntryCopy(.password, entryID: entry.id)
        HapticService.success()
    }
}

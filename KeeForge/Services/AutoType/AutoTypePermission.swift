#if os(macOS) && KEEFORGE_AUTO_TYPE
import AppKit
import Carbon.HIToolbox
import CoreGraphics

/// The post-event privilege, listed under Privacy & Security ▸ Accessibility
/// and, from macOS 27.3, ▸ System & App Protection Override.
/// Sandboxed apps may post events with it; the AX API stays off limits.
@MainActor
protocol AutoTypePermissionProviding: AnyObject {
    var isGranted: Bool { get }
    /// macOS 27.3 and later show no prompt: the user adds NextPass to the list
    /// by hand and has to pick Override System Protections, since a grant for
    /// chosen apps does not cover posted events.
    var requiresManualGrant: Bool { get }
    /// Shows the system prompt the first time; later calls only report the state.
    @discardableResult
    func request() -> Bool
    func openSystemSettings()
}

@MainActor
final class AutoTypePermission: AutoTypePermissionProviding {
    private static let settingsURL = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")

    var isGranted: Bool {
        CGPreflightPostEventAccess()
    }

    var requiresManualGrant: Bool {
        if #available(macOS 27.3, *) { true } else { false }
    }

    @discardableResult
    func request() -> Bool {
        CGRequestPostEventAccess()
    }

    func openSystemSettings() {
        // The request is what lists NextPass behind the pane's + button.
        if requiresManualGrant { request() }
        guard let url = Self.settingsURL else { return }
        NSWorkspace.shared.open(url)
    }

    /// Another app holds Secure Event Input (Terminal's Secure Keyboard Entry,
    /// some password fields), so synthetic keystrokes may be dropped.
    static func isSecureInputEnabled() -> Bool {
        IsSecureEventInputEnabled()
    }
}
#endif

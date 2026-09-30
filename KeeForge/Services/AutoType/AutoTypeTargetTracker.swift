#if os(macOS) && KEEFORGE_AUTO_TYPE
import AppKit

struct AutoTypeTarget: Sendable, Equatable {
    let processIdentifier: pid_t
    let bundleIdentifier: String?
    let name: String?
}

/// Where Auto-Type types, and moving focus there and back.
@MainActor
protocol AutoTypeWorkspace: AnyObject {
    /// The most recently active app other than NextPass, if it is still running.
    var previousTarget: AutoTypeTarget? { get }
    var frontmostProcessIdentifier: pid_t? { get }
    /// Hides NextPass and activates `target`.
    func handOff(to target: AutoTypeTarget)
    /// Brings NextPass back so a notice is not shown behind another app.
    func bringNextPassForward()
}

@MainActor
final class AutoTypeTargetTracker: AutoTypeWorkspace {
    private let workspace: NSWorkspace
    private var previousApplication: NSRunningApplication?
    private var observer: NSObjectProtocol?

    init(workspace: NSWorkspace = .shared) {
        self.workspace = workspace
    }

    func start() {
        guard observer == nil else { return }
        if let frontmost = workspace.frontmostApplication {
            record(frontmost)
        }
        observer = workspace.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            let application = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            MainActor.assumeIsolated {
                guard let application else { return }
                self?.record(application)
            }
        }
    }

    var previousTarget: AutoTypeTarget? {
        guard let previousApplication, previousApplication.isTerminated == false else { return nil }
        return AutoTypeTarget(
            processIdentifier: previousApplication.processIdentifier,
            bundleIdentifier: previousApplication.bundleIdentifier,
            name: previousApplication.localizedName
        )
    }

    var frontmostProcessIdentifier: pid_t? {
        workspace.frontmostApplication?.processIdentifier
    }

    func handOff(to target: AutoTypeTarget) {
        guard let application = NSRunningApplication(processIdentifier: target.processIdentifier) else { return }
        NSApp.yieldActivation(to: application)
        application.activate(from: .current, options: [])
        NSApp.hide(nil)
    }

    func bringNextPassForward() {
        NSApp.unhide(nil)
        NSApp.activate()
    }

    private func record(_ application: NSRunningApplication) {
        guard application.processIdentifier != ProcessInfo.processInfo.processIdentifier else { return }
        previousApplication = application
    }
}
#endif

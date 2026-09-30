#if os(macOS) && KEEFORGE_AUTO_TYPE
import AppKit
import Foundation

enum AutoTypeFailure: Error, Equatable, Sendable {
    case disabled
    case invalidSequence(AutoTypeSequenceError)
    case missingField(String)
    case nothingToType
    case noTargetApplication
    case targetChanged
    case targetQuit
    case secureInputEnabled
    case shortcutUnavailable(String)

    /// Also the help text of the disabled Perform Auto-Type action.
    static let disabledReason = String(localized: "Auto-Type is turned off for this entry or one of its groups.")

    var title: String {
        switch self {
        case .disabled: String(localized: "Auto-Type Is Off")
        case .invalidSequence, .missingField: String(localized: "Invalid Auto-Type Sequence")
        case .nothingToType: String(localized: "Nothing to Auto-Type")
        case .noTargetApplication: String(localized: "No App to Type Into")
        case .targetChanged, .targetQuit, .shortcutUnavailable: String(localized: "Auto-Type Stopped")
        case .secureInputEnabled: String(localized: "Secure Keyboard Entry Is On")
        }
    }

    var message: String {
        switch self {
        case .disabled:
            Self.disabledReason
        case .invalidSequence(let error):
            error.message
        case .missingField(let name):
            String(localized: "This entry has no field named “\(name)”. Nothing was typed.")
        case .shortcutUnavailable(let character):
            String(localized: "The current keyboard layout has no key for “\(character)”, so it can't be pressed with a modifier. Nothing was typed.")
        case .nothingToType:
            String(localized: "This entry's Auto-Type sequence has nothing to type.")
        case .noTargetApplication:
            String(localized: "Switch to the app you want to type into, then come back to NextPass and choose Perform Auto-Type.")
        case .targetChanged:
            String(localized: "Another app came to the front, so NextPass stopped typing.")
        case .targetQuit:
            String(localized: "The app you wanted to type into has quit. Nothing was typed.")
        case .secureInputEnabled:
            String(localized: "Another app has Secure Keyboard Entry turned on, which blocks typed input. Nothing was typed. Turn it off in that app (in Terminal: Terminal ▸ Secure Keyboard Entry) and try again.")
        }
    }
}

/// Runs one Auto-Type: gate → plan → hand-off → type. The plan is resolved
/// before focus moves, so a lock caused by NextPass deactivating does not stop
/// it; a hard lock (screen lock, sleep) cancels it.
@MainActor @Observable
final class AutoTypeCoordinator {
    struct Environment {
        var permission: any AutoTypePermissionProviding
        var workspace: any AutoTypeWorkspace
        var poster: any AutoTypeEventPosting
        /// Read once per run, after the hand-off, so it is the target's input source.
        var keyboardLayout: @MainActor () -> AutoTypeKeyboardLayout
        var isSecureInputEnabled: @MainActor () -> Bool
        /// The copy-password gate: the setting is on and the Mac can authenticate its owner.
        var requiresAuthentication: @MainActor () -> Bool
        var authenticate: @MainActor (_ reason: String) async -> Bool
        var sleep: @Sendable (Duration) async throws -> Void
        var presentFailure: @MainActor (AutoTypeFailure) -> Void
        var ownProcessIdentifier: pid_t
    }

    static let startDelay: Duration = .milliseconds(500)
    static let defaultKeyDelay: Duration = .milliseconds(25)

    var isShowingPermissionPrompt = false
    private(set) var isRunning = false

    @ObservationIgnored private let environment: Environment
    @ObservationIgnored private var typingTask: Task<Void, any Error>?

    init(environment: Environment) {
        self.environment = environment
    }

    var permission: any AutoTypePermissionProviding {
        environment.permission
    }

    /// Fire-and-forget entry point for menus, buttons, and the hotkey picker.
    /// `sequence` overrides the entry's effective one (a matched association's);
    /// `target` overrides the previously active app (the app the hotkey was pressed in).
    func start(entryID: UUID, in viewModel: DatabaseViewModel, sequence: String? = nil, target: AutoTypeTarget? = nil) {
        guard let groupChain = viewModel.currentRootGroup?.groupChain(toEntryID: entryID),
              let entry = groupChain.last?.entries.first(where: { $0.id == entryID })
        else { return }
        Task {
            await perform(entry: entry, groupChain: groupChain, sequence: sequence, target: target) {
                viewModel.autoTypeFieldResolver()
            }
        }
    }

    /// `groupChain` runs from the root to the entry's group. `fields` is read
    /// after authentication, so a database locked meanwhile types nothing.
    func perform(
        entry: KPEntry,
        groupChain: [KPGroup],
        sequence sequenceSource: String? = nil,
        target explicitTarget: AutoTypeTarget? = nil,
        fields: @MainActor () -> AutoTypeFieldResolver?
    ) async {
        guard isRunning == false else { return }
        isRunning = true
        defer { isRunning = false }

        guard entry.isAutoTypeEnabled(groupChain: groupChain) else {
            return environment.presentFailure(.disabled)
        }
        let sequence: AutoTypeSequence
        do {
            if let sequenceSource, sequenceSource.isEmpty == false {
                sequence = try AutoTypeSequenceParser.parse(sequenceSource)
            } else {
                sequence = try AutoTypeSequence.effective(for: entry, groupChain: groupChain)
            }
        } catch let error as AutoTypeSequenceError {
            return environment.presentFailure(.invalidSequence(error))
        } catch {
            return
        }
        if let missing = sequence.missingCustomField(in: entry) {
            return environment.presentFailure(.missingField(missing))
        }
        guard sequence.isEmpty == false else {
            return environment.presentFailure(.nothingToType)
        }
        guard let target = explicitTarget ?? environment.workspace.previousTarget,
              target.processIdentifier != environment.ownProcessIdentifier else {
            return environment.presentFailure(.noTargetApplication)
        }
        guard environment.permission.isGranted else {
            // The hotkey path runs while another app is in front.
            environment.workspace.bringNextPassForward()
            isShowingPermissionPrompt = true
            return
        }
        if sequence.requiresAuthentication(for: entry), environment.requiresAuthentication() {
            guard await environment.authenticate(String(localized: "Auto-Type password")) else { return }
        }
        guard let resolver = fields() else { return }

        let resolved = await Task.detached(priority: .userInitiated) {
            Result { try resolver.plan(for: sequence, entry: entry) }
        }.value
        let plan: AutoTypePlan
        switch resolved {
        case .success(let resolvedPlan):
            plan = resolvedPlan
        case .failure(let failure as AutoTypeFailure):
            return environment.presentFailure(failure)
        case .failure:
            return
        }
        guard plan.typesAnything else {
            return environment.presentFailure(.nothingToType)
        }

        environment.workspace.handOff(to: target)
        let task = Task { try await self.type(plan, into: target) }
        typingTask = task
        defer { typingTask = nil }

        do {
            try await task.value
        } catch let failure as AutoTypeFailure {
            environment.workspace.bringNextPassForward()
            environment.presentFailure(failure)
        } catch {
            // Cancelled by a hard lock: stop silently.
        }
    }

    /// Wired to `MacLockMonitor`. Deactivation is how Auto-Type starts, so the
    /// strict lock policy's trigger must not cancel it.
    func handleLockTrigger(_ trigger: MacLockMonitor.Trigger) {
        guard trigger != .appResignedActive else { return }
        typingTask?.cancel()
    }

    private func type(_ plan: AutoTypePlan, into target: AutoTypeTarget) async throws {
        try await environment.sleep(Self.startDelay)
        try ensureTargetIsFrontmost(target)
        guard environment.isSecureInputEnabled() == false else {
            throw AutoTypeFailure.secureInputEnabled
        }
        let layout = environment.keyboardLayout()
        if let character = plan.firstUnavailableShortcut(in: layout) {
            throw AutoTypeFailure.shortcutUnavailable(String(character))
        }

        var keyDelay = Self.defaultKeyDelay
        for step in plan.steps {
            switch step {
            case .text(let text):
                for character in text {
                    try ensureTargetIsFrontmost(target)
                    environment.poster.postText(String(character), layout: layout)
                    try await environment.sleep(keyDelay)
                }
            case .key(let key, let modifiers):
                try ensureTargetIsFrontmost(target)
                environment.poster.postKey(key, modifiers: modifiers, layout: layout)
                try await environment.sleep(keyDelay)
            case .delay(let duration):
                try await environment.sleep(duration)
            case .setKeyDelay(let duration):
                keyDelay = duration
            }
        }
    }

    private func ensureTargetIsFrontmost(_ target: AutoTypeTarget) throws {
        try Task.checkCancellation()
        guard environment.workspace.frontmostProcessIdentifier == target.processIdentifier else {
            throw AutoTypeFailure.targetChanged
        }
    }
}

extension AutoTypeFailure {
    @MainActor
    func presentAlert() {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = title
        alert.informativeText = message
        alert.addButton(withTitle: String(localized: "OK"))
        alert.runModal()
    }
}

extension AutoTypeCoordinator.Environment {
    static func live(workspace: AutoTypeTargetTracker) -> Self {
        Self(
            permission: AutoTypePermission(),
            workspace: workspace,
            poster: CGEventAutoTypePoster(),
            keyboardLayout: { .current() },
            isSecureInputEnabled: { AutoTypePermission.isSecureInputEnabled() },
            requiresAuthentication: {
                SettingsService.requireAuthenticationToCopyPasswords && BiometricService.canAuthenticateDeviceOwner
            },
            authenticate: { reason in
                do {
                    _ = try await BiometricService.authenticateDeviceOwner(reason: reason)
                    return true
                } catch {
                    return false
                }
            },
            sleep: { try await Task.sleep(for: $0) },
            presentFailure: { $0.presentAlert() },
            ownProcessIdentifier: ProcessInfo.processInfo.processIdentifier
        )
    }
}
#endif

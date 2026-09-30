#if os(macOS) && KEEFORGE_AUTO_TYPE
import AppKit
import KeyboardShortcuts
import SwiftUI

extension KeyboardShortcuts.Name {
    /// No default: the user records one in Settings. KeyboardShortcuts stores
    /// it in `UserDefaults` itself.
    static let autoType = Self("autoType")
}

/// The Settings row's recorder. It warns about shortcuts the system or the
/// menu bar already uses.
struct AutoTypeHotkeyRecorder: View {
    var body: some View {
        KeyboardShortcuts.Recorder(for: .autoType) {
            Text("Auto-Type Hotkey")
        }
    }
}

/// Owns the global hotkey and the picker it opens. Registered while NextPass runs.
@MainActor
final class AutoTypeHotkeyService {
    let picker: AutoTypePickerViewModel
    private let panel: AutoTypePickerPanel
    private var isStarted = false

    init(vault: @escaping @MainActor () -> DatabaseViewModel?, coordinator: AutoTypeCoordinator) {
        let panel = AutoTypePickerPanel()
        self.panel = panel
        picker = AutoTypePickerViewModel(environment: .init(
            ownProcessIdentifier: ProcessInfo.processInfo.processIdentifier,
            frontmostApplication: {
                NSWorkspace.shared.frontmostApplication.map {
                    AutoTypeTarget(processIdentifier: $0.processIdentifier, bundleIdentifier: $0.bundleIdentifier, name: $0.localizedName)
                }
            },
            isRunning: { target in
                NSRunningApplication(processIdentifier: target.processIdentifier)?.isTerminated == false
            },
            unlockedDatabases: {
                guard let viewModel = vault(), viewModel.state == .unlocked, let root = viewModel.currentRootGroup else { return [] }
                return [AutoTypeDatabase(id: viewModel.databaseReference.id, name: viewModel.databaseDisplayName, root: root)]
            },
            alwaysAsk: { SettingsService.autoTypeAlwaysAsk },
            presentForUnlock: { BrowserBridgeConnector.presentForUnlock() },
            setPickerVisible: { visible in
                if visible {
                    panel.show()
                } else {
                    panel.hide()
                }
            },
            type: { candidate, target in
                guard let viewModel = vault(), viewModel.databaseReference.id == candidate.databaseID else { return }
                coordinator.start(entryID: candidate.entryID, in: viewModel, sequence: candidate.sequence, target: target)
            },
            presentFailure: { failure in
                NSApp.activate()
                failure.presentAlert()
            },
            beep: { NSSound.beep() },
            now: { Date() }
        ))
        panel.viewModel = picker
    }

    func start() {
        guard isStarted == false else { return }
        isStarted = true
        // Key-up, so the hotkey's own modifiers are more likely released
        // before typing starts.
        KeyboardShortcuts.onKeyUp(for: .autoType) { [weak self] in
            self?.picker.handleHotkey()
        }
    }
}
#endif

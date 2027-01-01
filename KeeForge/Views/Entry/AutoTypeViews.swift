#if os(macOS) && KEEFORGE_AUTO_TYPE
import SwiftUI

/// Perform Auto-Type in an entry row's context menu and the entry detail
/// toolbar, with KeePassXC's submenu of sequences. Renders nothing where the
/// app did not install the coordinator.
struct AutoTypeEntryAction: View {
    enum Placement {
        case contextMenu
        case toolbar

        var identifier: String {
            switch self {
            case .contextMenu: "entry-row.auto-type-context"
            case .toolbar: "entry-detail.auto-type"
            }
        }
    }

    let entryID: UUID
    let viewModel: DatabaseViewModel
    let placement: Placement
    @Environment(AutoTypeCoordinator.self) private var coordinator: AutoTypeCoordinator?

    var body: some View {
        if let coordinator, viewModel.sessionKey != nil, let menu = viewModel.autoTypeMenu(forEntryID: entryID) {
            let isEnabled = viewModel.isAutoTypeEnabled(forEntryID: entryID)
            Group {
                switch placement {
                case .contextMenu:
                    Menu("Perform Auto-Type") {
                        items(menu, coordinator: coordinator)
                    }
                case .toolbar:
                    Menu {
                        items(menu, coordinator: coordinator)
                    } label: {
                        Label("Perform Auto-Type", systemImage: "keyboard")
                    } primaryAction: {
                        coordinator.start(entryID: entryID, in: viewModel)
                    }
                }
            }
            .disabled(coordinator.isRunning || isEnabled == false)
            .help(isEnabled ? Text("Perform Auto-Type") : Text(AutoTypeFailure.disabledReason))
            .accessibilityIdentifier(placement.identifier)
        }
    }

    @ViewBuilder
    private func items(_ menu: AutoTypeMenu, coordinator: AutoTypeCoordinator) -> some View {
        item(menu.effective, coordinator: coordinator)
        Divider()
        ForEach(menu.fields) { field in
            item(field, coordinator: coordinator)
        }
    }

    private func item(_ item: AutoTypeMenu.Item, coordinator: AutoTypeCoordinator) -> some View {
        Button {
            coordinator.start(entryID: entryID, in: viewModel, sequence: item.sequence)
        } label: {
            Text(verbatim: item.title)
        }
        .disabled(item.isEnabled == false)
        .accessibilityIdentifier("\(placement.identifier).\(item.id)")
    }
}

/// Shown instead of typing when NextPass lacks the post-event privilege.
struct AutoTypePermissionView: View {
    let permission: any AutoTypePermissionProviding
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Label("Allow NextPass to Type", systemImage: "keyboard")
                .font(.title2.weight(.semibold))

            if permission.requiresManualGrant {
                Text("Auto-Type types an entry's username and password into the app you were using, as if you typed them yourself. macOS lists this permission under Privacy & Security ▸ System & App Protection Override.")
                    .fixedSize(horizontal: false, vertical: true)
                Text("In System Settings, click +, choose NextPass and then Override System Protections. Allowing only selected apps is not enough for typing.")
                    .fixedSize(horizontal: false, vertical: true)
                Text("macOS then warns about everything this permission could allow and asks you to confirm each point. NextPass uses it only to type.")
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text("Auto-Type types an entry's username and password into the app you were using, as if you typed them yourself. macOS asks you once to allow this under Privacy & Security ▸ Accessibility.")
                    .fixedSize(horizontal: false, vertical: true)
            }

            Text("After allowing NextPass there, choose Perform Auto-Type again.")
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            HStack {
                Button("Cancel", role: .cancel) {
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)

                Spacer()

                if permission.requiresManualGrant {
                    Button("Open System Settings") {
                        permission.openSystemSettings()
                        dismiss()
                    }
                    .keyboardShortcut(.defaultAction)
                    .accessibilityIdentifier("auto-type-permission.open-settings")
                } else {
                    Button("Open System Settings") {
                        permission.openSystemSettings()
                        dismiss()
                    }
                    .accessibilityIdentifier("auto-type-permission.open-settings")

                    Button("Allow Typing…") {
                        permission.request()
                        dismiss()
                    }
                    .keyboardShortcut(.defaultAction)
                    .accessibilityIdentifier("auto-type-permission.grant")
                }
            }
        }
        .padding(24)
        .frame(width: 460)
    }
}
#endif

#if os(macOS) && KEEFORGE_AUTO_TYPE
import AppKit
import SwiftUI

/// The hotkey's picker window: a floating panel that takes keyboard focus
/// without activating NextPass, so the target app stays frontmost and the
/// `appDeactivates` lock is not involved until typing hands off.
@MainActor
final class AutoTypePickerPanel {
    weak var viewModel: AutoTypePickerViewModel?
    private var panel: KeyPanel?

    func show() {
        guard let viewModel else { return }
        hide()
        let panel = KeyPanel(
            contentRect: NSRect(x: 0, y: 0, width: 520, height: 380),
            styleMask: [.nonactivatingPanel, .titled, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.isMovableByWindowBackground = true
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        // Over full-screen Remote Desktop and VM windows, on whichever Space is current.
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.sharingType = SettingsService.blockScreenCapture ? .none : .readOnly
        panel.contentView = NSHostingView(rootView: AutoTypePickerView(viewModel: viewModel))
        panel.onKey = { [weak viewModel] key in
            switch key {
            case .up: viewModel?.moveSelection(by: -1)
            case .down: viewModel?.moveSelection(by: 1)
            case .return: viewModel?.confirm()
            case .escape: viewModel?.cancel()
            }
        }
        // Clicking back into the target app dismisses the picker, as Spotlight does.
        panel.onResignKey = { [weak viewModel] in viewModel?.cancel() }
        panel.center()
        self.panel = panel
        panel.makeKeyAndOrderFront(nil)
    }

    func hide() {
        guard let panel else { return }
        self.panel = nil
        panel.onResignKey = nil
        panel.orderOut(nil)
    }
}

/// Up, Down, Return, and Escape reach the picker whichever control has focus.
/// The search field's editor would otherwise take them first, so they are
/// caught before dispatch — the same AppKit escape hatch as the workspace's
/// `MacSearchFieldKeys`.
private final class KeyPanel: NSPanel {
    enum Key {
        case up, down, `return`, escape
    }

    var onKey: ((Key) -> Void)?
    var onResignKey: (() -> Void)?

    override var canBecomeKey: Bool { true }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown,
           event.modifierFlags.isDisjoint(with: [.command, .option, .control, .shift]),
           let key = Self.key(for: event) {
            onKey?(key)
            return
        }
        super.sendEvent(event)
    }

    override func resignKey() {
        super.resignKey()
        onResignKey?()
    }

    private static func key(for event: NSEvent) -> Key? {
        switch event.keyCode {
        case 53: return .escape
        case 36, 76: return .return
        default: break
        }
        switch event.specialKey {
        case .upArrow: return .up
        case .downArrow: return .down
        default: return nil
        }
    }
}

struct AutoTypePickerView: View {
    @Bindable var viewModel: AutoTypePickerViewModel
    @FocusState private var isSearchFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 8) {
                Group {
                    if let name = viewModel.target?.name {
                        Text("Auto-Type into \(name)")
                    } else {
                        Text("Auto-Type")
                    }
                }
                .font(.headline)
                TextField("Search Entries", text: $viewModel.query)
                    .textFieldStyle(.roundedBorder)
                    .focused($isSearchFocused)
                    .accessibilityIdentifier("auto-type-picker.search")
            }
            .padding(12)

            Divider()

            if viewModel.rows.isEmpty {
                emptyState
            } else {
                rowList
            }

            Divider()

            HStack {
                Text("Return types the selected entry.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Cancel") { viewModel.cancel() }
                    .accessibilityIdentifier("auto-type-picker.cancel")
            }
            .padding(10)
        }
        .frame(width: 520, height: 380)
        .onAppear { isSearchFocused = true }
    }

    private var emptyState: some View {
        VStack(spacing: 6) {
            Spacer()
            if viewModel.query.isEmpty {
                Text("No entries match this app.")
                    .font(.headline)
                Text("Search to choose any entry.")
                    .foregroundStyle(.secondary)
            } else {
                Text("No Results")
                    .font(.headline)
            }
            Spacer()
        }
        .frame(maxWidth: .infinity)
    }

    private var rowList: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    ForEach(Array(viewModel.rows.enumerated()), id: \.element.id) { index, row in
                        if index == viewModel.matchRowCount {
                            Text("All Entries")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 8)
                                .padding(.top, index == 0 ? 0 : 8)
                        }
                        AutoTypePickerRow(row: row, index: index, isSelected: index == viewModel.selectedIndex)
                            .id(row.id)
                            .contentShape(Rectangle())
                            .onTapGesture { viewModel.choose(index) }
                    }
                }
                .padding(6)
            }
            .onChange(of: viewModel.selectedIndex) { _, index in
                guard viewModel.rows.indices.contains(index) else { return }
                proxy.scrollTo(viewModel.rows[index].id)
            }
        }
    }
}

private struct AutoTypePickerRow: View {
    let row: AutoTypeCandidate
    let index: Int
    let isSelected: Bool

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(row.title.isEmpty ? String(localized: "Untitled") : row.title)
                    .fontWeight(.medium)
                    .lineLimit(1)
                if row.username.isEmpty == false {
                    Text(row.username)
                        .font(.callout)
                        .foregroundStyle(isSelected ? .primary : .secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 12)
            VStack(alignment: .trailing, spacing: 2) {
                Text(row.databaseName)
                    .font(.caption)
                    .lineLimit(1)
                if let reason = row.reason.label {
                    Text(reason)
                        .font(.caption)
                        .foregroundStyle(isSelected ? .primary : .secondary)
                        .lineLimit(1)
                        .accessibilityIdentifier("auto-type-picker.match-reason.\(index)")
                }
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(isSelected ? Color.accentColor.opacity(0.25) : .clear, in: RoundedRectangle(cornerRadius: 6))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("auto-type-picker.row.\(index)")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

extension AutoTypeCandidate.Reason {
    var label: String? {
        switch self {
        case .window(let pattern): String(localized: "Matches “\(pattern)”")
        case .title: String(localized: "Title matches the app")
        case .url: String(localized: "URL matches the app")
        case .search: nil
        }
    }
}
#endif

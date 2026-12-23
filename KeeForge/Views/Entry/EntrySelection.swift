import SwiftUI

// Selection mode for the entry lists: the context-menu item that starts it, the
// row it turns an entry into, and the bar that ends it or acts on what was
// picked. Shared so the shells cannot drift in wording, gating, or
// identifiers. The selection itself is `DatabaseViewModel.entrySelection`.

/// The Select Entries item every entry row's context menu offers, after Move
/// to Group, behind that item's gate: an entry that cannot be moved cannot be
/// picked either.
struct EntryRowSelectAction: View {
    let entryID: UUID
    let viewModel: DatabaseViewModel

    var body: some View {
        if EntryRowMoveAction.isAvailable(entryID: entryID, viewModel: viewModel) {
            Button("Select Entries") {
                viewModel.beginEntrySelection(with: entryID)
            }
            .accessibilityIdentifier("entry-row.select-context")
        }
    }
}

struct EntrySelectionIndicator: View {
    let isSelected: Bool

    var body: some View {
        Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
            .font(.title3)
            .foregroundStyle(isSelected ? Color.accentColor : Color.secondary)
            .accessibilityHidden(true)
    }
}

/// An entry row while its list is in selection mode: a tap picks the entry
/// instead of opening it, and the row offers no other action. An entry that
/// cannot be picked stays visible but takes no taps.
struct EntrySelectionRow<Row: View>: View {
    let entryID: UUID
    let viewModel: DatabaseViewModel
    /// The identifier the row carries outside selection mode.
    let identifier: String
    @ViewBuilder let row: Row

    var body: some View {
        let isSelectable = EntryRowMoveAction.isAvailable(entryID: entryID, viewModel: viewModel)
        let isSelected = viewModel.entrySelection?.contains(entryID) == true
        Button {
            viewModel.toggleEntrySelection(entryID)
        } label: {
            HStack(spacing: 12) {
                EntrySelectionIndicator(isSelected: isSelected)
                    .opacity(isSelectable ? 1 : 0)
                row
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isSelectable == false)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier(identifier)
    }
}

/// What a list shows along its bottom edge in selection mode: how many entries
/// are picked, the way out, Move to Group, and Delete. It hands both actions
/// back rather than presenting them, because each shell hosts the picker and
/// the confirmation itself.
struct EntrySelectionBar: View {
    let viewModel: DatabaseViewModel
    let onMove: (PendingMove) -> Void
    let onDelete: (PendingDeletion) -> Void

    var body: some View {
        if let selection = viewModel.entrySelection {
            VStack(spacing: 0) {
                Divider()
                // The sidebar and content columns get narrow enough that long
                // translations of the buttons leave the count no room.
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 12) {
                        cancelButton
                        Spacer(minLength: 8)
                        countLabel(for: selection)
                        Spacer(minLength: 8)
                        moveButton(for: selection)
                        deleteButton(for: selection)
                    }
                    VStack(spacing: 6) {
                        countLabel(for: selection)
                        HStack(spacing: 12) {
                            cancelButton
                            Spacer(minLength: 8)
                            moveButton(for: selection)
                            deleteButton(for: selection)
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
            }
            .background(.bar)
        }
    }

    private var cancelButton: some View {
        Button("Cancel") {
            viewModel.endEntrySelection()
        }
        .keyboardShortcut(.cancelAction)
        .accessibilityIdentifier("entry-selection.cancel")
    }

    private func countLabel(for selection: Set<UUID>) -> some View {
        Text(selection.isEmpty ? String(localized: "Select Entries") : String(localized: "\(selection.count) entries"))
            .font(.subheadline.weight(.medium))
            .lineLimit(1)
            .accessibilityIdentifier("entry-selection.count")
    }

    private func moveButton(for selection: Set<UUID>) -> some View {
        Button("Move to Group") {
            onMove(.entries(selection))
        }
        .disabled(selection.isEmpty || viewModel.isReadOnly)
        .accessibilityIdentifier("entry-selection.move")
    }

    private func deleteButton(for selection: Set<UUID>) -> some View {
        Button("Delete", role: .destructive) {
            onDelete(.entries(selection))
        }
        .disabled(selection.isEmpty || viewModel.isReadOnly)
        .accessibilityIdentifier("entry-selection.delete")
    }
}

extension View {
    /// Hosts the selection bar on a screen that lists entries.
    func entrySelectionBar(
        viewModel: DatabaseViewModel,
        onMove: @escaping (PendingMove) -> Void,
        onDelete: @escaping (PendingDeletion) -> Void
    ) -> some View {
        safeAreaInset(edge: .bottom, spacing: 0) {
            EntrySelectionBar(viewModel: viewModel, onMove: onMove, onDelete: onDelete)
        }
    }
}

/// Hosts a list's own selection bar, and nothing when the list renders inline
/// inside a screen that already shows one — the split `ListScopedDeletionAlert`
/// makes for the delete confirmation, so one screen never stacks two bars.
struct ListScopedSelectionBar: ViewModifier {
    let viewModel: DatabaseViewModel
    let isHosted: Bool
    let onMove: (PendingMove) -> Void
    let onDelete: (PendingDeletion) -> Void

    func body(content: Content) -> some View {
        if isHosted {
            content.entrySelectionBar(viewModel: viewModel, onMove: onMove, onDelete: onDelete)
        } else {
            content
        }
    }
}

import CoreTransferable
import SwiftUI
import UniformTypeIdentifiers

extension UTType {
    /// Declared in both apps' `Info.plist` and conforming only to
    /// `public.data`, so no other app or text field accepts the drag.
    static let nextPassEntryReference = UTType(exportedAs: "at.kw.nextpass.entry-reference")
}

/// What an entry row carries while it is dragged: the entry's ID, never any of
/// its fields.
struct EntryDragItem: Codable, Transferable {
    let entryID: UUID

    static var transferRepresentation: some TransferRepresentation {
        CodableRepresentation(contentType: .nextPassEntryReference)
    }
}

extension View {
    /// Lets the row be dragged onto a group whenever Move to Group is offered
    /// for it.
    func entryDragSource(entryID: UUID, viewModel: DatabaseViewModel) -> some View {
        modifier(EntryDragSource(entryID: entryID, viewModel: viewModel))
    }

    /// Makes a group row accept dropped entries and move them into the group.
    func entryDropTarget(groupID: UUID, viewModel: DatabaseViewModel) -> some View {
        modifier(EntryDropTarget(groupID: groupID, viewModel: viewModel))
    }
}

private struct EntryDragSource: ViewModifier {
    let entryID: UUID
    let viewModel: DatabaseViewModel

    func body(content: Content) -> some View {
        if EntryRowMoveAction.isAvailable(entryID: entryID, viewModel: viewModel) {
            content.draggable(EntryDragItem(entryID: entryID))
        } else {
            content
        }
    }
}

private struct EntryDropTarget: ViewModifier {
    let groupID: UUID
    let viewModel: DatabaseViewModel
    @State private var isTargeted = false

    func body(content: Content) -> some View {
        if viewModel.canDropEntries(intoGroupID: groupID) {
            content
                .dropDestination(for: EntryDragItem.self) { items, _ in
                    drop(items.map(\.entryID))
                } isTargeted: {
                    isTargeted = $0
                }
                .background {
                    if isTargeted {
                        RoundedRectangle(cornerRadius: 6)
                            .fill(Color.accentColor.opacity(0.2))
                    }
                }
        } else {
            content
        }
    }

    private func drop(_ entryIDs: [UUID]) -> Bool {
        do {
            guard try viewModel.moveDroppedEntries(entryIDs, toGroupID: groupID) else { return false }
            Task {
                await viewModel.saveHandlingError()
            }
            return true
        } catch {
            viewModel.presentSaveError(error)
            return false
        }
    }
}


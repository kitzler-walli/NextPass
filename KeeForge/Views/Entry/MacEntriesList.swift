#if os(macOS)
import SwiftUI

/// A macOS entry list backed by a native `List(selection:)` bound to
/// `DatabaseViewModel.selectedEntryID`, so arrow keys, type-select, and the
/// focus ring come from AppKit rather than being hand-rolled.
///
/// Search results and the tag browser use this instead of the shared
/// `EntryListView`, whose rows are buttons that swallow the click the list
/// needs to move its selection. The group column (`MacEntriesColumn`) shares
/// the row through `MacEntryRow` but keeps its own shell, because it raises
/// move and delete to the workspace — the sidebar and the menu-bar commands
/// share those hosts. Here the hosts are list-scoped, the way `EntryListView`
/// hosts them: outside the rows, so deleting the last entry cannot strand a
/// presentation.
struct MacEntriesList: View {
    @Bindable var viewModel: DatabaseViewModel
    let entries: [KPEntry]
    /// These lists draw entries from more than one group, so each row says
    /// where its entry lives — matching what `EntryListView` shows on iOS.
    var showsFolderPath: Bool = true
    /// Kept as the iOS lists' identifier so both platforms' UI tests match the
    /// same rows; the group column uses `entry.navlink`.
    var rowIdentifier: String = "search.entry.navlink"
    var showsVerificationCodes = false
    /// A change hands keyboard focus to the list; search results use it to
    /// take over from the search field on an arrow key.
    var focusRequestID = 0
    /// Set by containers that already host a `PendingDeletion` on this
    /// presentation context — the workspace content column, which renders both
    /// the search results and the tag browser. A second `.alert(item:)` there
    /// collides with the container's and SwiftUI silently drops one, so the row
    /// raises its confirmation instead of hosting it.
    var onRequestDeletion: ((PendingDeletion) -> Void)? = nil

    @FocusState private var isListFocused: Bool
    @State private var listSelection: UUID?
    @State private var pendingDeletion: PendingDeletion?
    @State private var pendingMove: PendingMove?
    @State private var pendingMerge: PendingMerge?
    /// The prefilled New Entry form a Duplicate raised. Hosted here rather
    /// than raised to the workspace the way the group column does it, because
    /// these lists own their presentations.
    @State private var duplicateEditor: EntryEditViewModel?

    var body: some View {
        List(entries, selection: $listSelection) { entry in
            MacEntryRow(
                entry: entry,
                viewModel: viewModel,
                showsFolderPath: showsFolderPath,
                showsVerificationCodes: showsVerificationCodes,
                rowIdentifier: rowIdentifier,
                isListFocused: $isListFocused,
                onOpenEntry: openEntry,
                onRequestMove: { pendingMove = $0 },
                onRequestMerge: { pendingMerge = $0 },
                onRequestDuplicate: { duplicateEditor = $0 },
                onRequestDeletion: requestDeletion
            )
        }
        .listStyle(.inset)
        .focused($isListFocused)
        .macEntrySelection($listSelection, viewModel: viewModel)
        .macCopiesSelectedPassword(viewModel: viewModel)
        .onChange(of: focusRequestID) { _, _ in
            isListFocused = true
        }
        .onKeyPress(.return) {
            guard let entryID = viewModel.commandEntryID else { return .ignored }
            openEntry(entryID)
            return .handled
        }
        .modifier(
            ListScopedDeletionAlert(
                pending: $pendingDeletion,
                viewModel: viewModel,
                isHosted: onRequestDeletion == nil
            )
        )
        .sheet(item: $pendingMove) { pending in
            MoveToGroupPickerView(
                options: pending.destinationOptions(viewModel: viewModel)
            ) { destinationGroupID in
                pending.apply(destinationGroupID: destinationGroupID, viewModel: viewModel)
            }
        }
        .entryMergeSheet(item: $pendingMerge, viewModel: viewModel)
        .sheet(item: $duplicateEditor) { formViewModel in
            NavigationStack {
                EntryEditView(
                    formViewModel: formViewModel,
                    databaseViewModel: viewModel
                ) { completion in
                    duplicateEditor = nil
                    if case .created(let entryID) = completion {
                        viewModel.selectCreatedEntry(entryID)
                    }
                }
            }
            .macSheetFrame()
        }
    }

    /// Hands the row's confirmation to the container's host, or to this list's
    /// own when it has none.
    private func requestDeletion(_ deletion: PendingDeletion) {
        if let onRequestDeletion {
            onRequestDeletion(deletion)
        } else {
            pendingDeletion = deletion
        }
    }

    /// Routed through the view model's Edit Entry seam rather than a local
    /// sheet, so Return and double-click land on the one editor the workspace
    /// hosts — the same one ⌘E opens.
    private func openEntry(_ entryID: UUID) {
        viewModel.selectedEntryID = entryID
        viewModel.requestEntryEdit()
    }
}

extension View {
    /// Mirrors `DatabaseViewModel.selectedEntryID` into a list's local
    /// selection. A click in the list's empty area deselects in AppKit and
    /// writes nil: the view model keeps its entry, and the local value is
    /// restored, since only a real change makes the table highlight it again.
    ///
    /// A selection the list did not make itself — the entry reopened after
    /// unlock, a new or duplicated entry — is scrolled into view by
    /// `MacSelectedRowScroller`; AppKit only does that for clicks and arrow keys.
    func macEntrySelection(_ listSelection: Binding<UUID?>, viewModel: DatabaseViewModel) -> some View {
        onChange(of: viewModel.selectedEntryID, initial: true) { _, entryID in
            listSelection.wrappedValue = entryID
        }
        .onChange(of: listSelection.wrappedValue) { _, entryID in
            if let entryID {
                viewModel.selectedEntryID = entryID
            } else {
                listSelection.wrappedValue = viewModel.selectedEntryID
            }
        }
        .background(MacSelectedRowScroller(selection: viewModel.selectedEntryID))
    }

    /// Edit ▸ Copy (⌘C) on a focused entry list or entry detail copies the
    /// selected entry's password, the way KeePassXC does. Scoped by the
    /// responder chain, so ⌘C in the search field, an editor, or selected
    /// detail text still copies that text.
    func macCopiesSelectedPassword(viewModel: DatabaseViewModel) -> some View {
        onCopyCommand {
            guard let entryID = viewModel.commandEntryID,
                  let entry = viewModel.entry(withID: entryID) else { return [] }
            // Deferred past this handler, which writes the providers it returns
            // to the pasteboard; the copy goes through `ClipboardService`
            // (concealed type, expiry) and may first wait on authentication.
            Task { @MainActor in
                EntryRowCopyActions.copyPassword(of: entry, viewModel: viewModel)
            }
            return []
        }
    }
}

/// One row of a macOS entry list. Shared by `MacEntriesList` and the group
/// column so a right-click offers the same actions wherever an entry is shown.
struct MacEntryRow: View {
    let entry: KPEntry
    @Bindable var viewModel: DatabaseViewModel
    var showsFolderPath: Bool = false
    var showsVerificationCodes = false
    var rowIdentifier: String = "entry.navlink"
    @FocusState.Binding var isListFocused: Bool
    let onOpenEntry: (UUID) -> Void
    let onRequestMove: (PendingMove) -> Void
    let onRequestMerge: (PendingMerge) -> Void
    let onRequestDuplicate: (EntryEditViewModel) -> Void
    let onRequestDeletion: (PendingDeletion) -> Void

    var body: some View {
        // `KPEntry` equality is by ID, so a list handed the same matches after
        // an edit (adding a TOTP code) keeps passing the pre-edit entry.
        let entry = viewModel.entry(withID: self.entry.id) ?? self.entry
        // In selection mode a click picks the entry instead of showing it, and
        // the row offers nothing else. An entry that cannot be picked keeps
        // behaving as a plain row.
        let selection = viewModel.entrySelection
        let isSelectable = selection != nil && EntryRowMoveAction.isAvailable(entryID: entry.id, viewModel: viewModel)
        let isSelected = selection?.contains(entry.id) == true
        HStack(spacing: 8) {
            if isSelectable {
                EntrySelectionIndicator(isSelected: isSelected)
            }
            EntryRow(
                entry: entry,
                username: viewModel.resolvingFieldReferences(entry.username),
                customIconData: viewModel.customIconData(for: entry),
                folderPath: showsFolderPath ? viewModel.folderPath(forEntryID: entry.id) : nil,
                liveCodeSessionKey: showsVerificationCodes ? viewModel.sessionKey : nil
            )
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .macSelectableRowHover()
        // Any tap gesture on a row consumes the click the enclosing `List`
        // would have used to move its selection, so the single-click case has
        // to be handled here as well.
        //
        // The double-click must arrive as a *simultaneous* gesture attached
        // after the single tap, not as a second `onTapGesture(count: 2)`
        // before it. Two plain tap gestures compose exclusively: the
        // single-click handler cannot run until SwiftUI has ruled out a second
        // click, which parks selection — and with it the detail pane — behind
        // `NSEvent.doubleClickInterval` (0.5s by default). Measured on this
        // row's shape: 353ms exclusive, 3ms simultaneous.
        .onTapGesture {
            if isSelectable {
                viewModel.toggleEntrySelection(entry.id)
            } else {
                viewModel.selectedEntryID = entry.id
            }
            isListFocused = true
        }
        .simultaneousGesture(
            TapGesture(count: 2).onEnded {
                guard selection == nil else { return }
                onOpenEntry(entry.id)
            }
        )
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier(rowIdentifier)
        .contextMenu {
            if selection == nil {
                menuItems(for: entry)
            }
        }
        .entryDragSource(entryID: entry.id, viewModel: viewModel)
    }

    @ViewBuilder
    private func menuItems(for entry: KPEntry) -> some View {
        Group {
            EntryRowCopyActions(entry: entry, viewModel: viewModel)

            EntryRowDuplicateAction(entryID: entry.id, viewModel: viewModel) { editor in
                onRequestDuplicate(editor)
            }

            EntryRowMoveAction(entryID: entry.id, viewModel: viewModel) { move in
                onRequestMove(move)
            }

            EntryRowSelectAction(entryID: entry.id, viewModel: viewModel)

            EntryRowMergeAction(entryID: entry.id, viewModel: viewModel) { merge in
                onRequestMerge(merge)
            }

            if viewModel.isReadOnly == false {
                Button(sendToRecycleBin ? "Delete" : "Delete Permanently", role: .destructive) {
                    onRequestDeletion(
                        .entry(
                            PendingEntryDeletion(
                                entryID: entry.id,
                                sendToRecycleBin: sendToRecycleBin
                            )
                        )
                    )
                }
                .accessibilityIdentifier(
                    sendToRecycleBin ? "entry-row.delete-context" : "entry-row.delete-permanent"
                )
            }
        }
    }

    private var sendToRecycleBin: Bool {
        viewModel.isEntryInRecycleBin(entryID: entry.id) == false
    }
}
/// Keeps a list's selected row visible. `ScrollViewReader.scrollTo` does
/// nothing for a list that is still loading its rows, which is the case right
/// after unlock, so this asks the list's own table once it has the row.
private struct MacSelectedRowScroller: NSViewRepresentable {
    let selection: UUID?

    func makeNSView(context: Context) -> Probe {
        Probe()
    }

    func updateNSView(_ probe: Probe, context: Context) {
        guard context.coordinator.selection != selection else { return }
        context.coordinator.selection = selection
        probe.selectionChanged()
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    final class Coordinator {
        var selection: UUID?
    }

    final class Probe: NSView {
        private weak var table: NSTableView?
        private var needsScroll = true

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            scheduleScroll()
        }

        func selectionChanged() {
            needsScroll = true
            scheduleScroll()
        }

        private func scheduleScroll() {
            DispatchQueue.main.async { [weak self] in
                self?.scrollIfNeeded()
            }
        }

        private func scrollIfNeeded() {
            guard needsScroll, let table = attachedTable(), table.window != nil,
                  table.selectedRow >= 0, table.bounds.height > 0 else { return }
            needsScroll = false
            table.scrollRowToVisible(table.selectedRow)
        }

        /// The table of the list this view is the background of: the nearest
        /// ancestor's first table. Its selection and frame notifications retry
        /// a scroll that came before the row existed.
        private func attachedTable() -> NSTableView? {
            if let table { return table }
            var ancestor = superview
            while let view = ancestor {
                if let found = view.firstDescendantTable() {
                    table = found
                    found.postsFrameChangedNotifications = true
                    for name in [NSTableView.selectionDidChangeNotification, NSView.frameDidChangeNotification] {
                        NotificationCenter.default.addObserver(self, selector: #selector(tableChanged), name: name, object: found)
                    }
                    return found
                }
                ancestor = view.superview
            }
            return nil
        }

        @objc private func tableChanged(_ notification: Notification) {
            scheduleScroll()
        }
    }
}

private extension NSView {
    func firstDescendantTable() -> NSTableView? {
        for subview in subviews {
            if let table = subview as? NSTableView ?? subview.firstDescendantTable() {
                return table
            }
        }
        return nil
    }
}
#endif

import SwiftUI

/// The entries of one `EntryCollection`, re-derived on every render like
/// `TagEntriesView` so edits and deletions show up at once.
struct EntryCollectionView: View {
    let collection: EntryCollection
    @Bindable var viewModel: DatabaseViewModel
    var onSelectEntry: ((KPEntry) -> Void)? = nil
    var onRequestDeletion: ((PendingDeletion) -> Void)? = nil

    var body: some View {
        let entries = viewModel.sortedEntries(viewModel.entries(in: collection))
        Group {
            if entries.isEmpty {
                ContentUnavailableView(
                    "No Entries",
                    systemImage: collection.systemImage,
                    description: Text(emptyDescription)
                )
            } else {
                ShellEntriesList(
                    entries: entries,
                    viewModel: viewModel,
                    onSelectEntry: onSelectEntry,
                    onRequestDeletion: onRequestDeletion,
                    showsVerificationCodes: collection == .verificationCodes
                )
                .accessibilityIdentifier("entry-collection.list")
            }
        }
        .modifier(ShellListTitle(title: collection.title))
    }

    private var emptyDescription: String {
        switch collection {
        case .allEntries: String(localized: "This database has no entries yet.")
        case .verificationCodes: String(localized: "No entry has a verification code.")
        }
    }
}

/// One row leading to an `EntryCollection`, in the home list's top section.
struct EntryCollectionRow: View {
    let collection: EntryCollection
    @Bindable var viewModel: DatabaseViewModel

    var body: some View {
        HStack {
            Image(systemName: collection.systemImage)
                .foregroundStyle(.tint)
                .frame(width: 28)

            VStack(alignment: .leading) {
                Text(collection.title)
                    .font(.body)
                Text("\(viewModel.entryCount(in: collection)) entries")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }
}

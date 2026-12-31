import Foundation

/// A list of entries gathered from every group, shown from the sidebar.
enum EntryCollection: String, Hashable, CaseIterable {
    case allEntries
    case verificationCodes

    var sidebarItem: SidebarItem {
        switch self {
        case .allEntries: .allEntries
        case .verificationCodes: .verificationCodes
        }
    }

    var title: String { sidebarItem.title }

    var systemImage: String {
        switch self {
        case .allEntries: "square.stack"
        case .verificationCodes: "clock.badge.checkmark"
        }
    }

    func contains(_ entry: KPEntry) -> Bool {
        switch self {
        case .allEntries: true
        case .verificationCodes: entry.hasTOTP
        }
    }
}

extension DatabaseViewModel {
    /// The collection's entries outside the recycle bin, in tree order.
    func entries(in collection: EntryCollection) -> [KPEntry] {
        _ = contentRevision
        return (visibleRootGroup?.allEntries ?? []).filter {
            isEntryInRecycleBin(entryID: $0.id) == false && collection.contains($0)
        }
    }

    func entryCount(in collection: EntryCollection) -> Int {
        entries(in: collection).count
    }
}

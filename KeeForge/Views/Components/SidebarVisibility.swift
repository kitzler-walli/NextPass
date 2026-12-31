import SwiftUI

/// Which `SidebarItem`s Settings has switched on, read so that a view redraws
/// the moment a switch changes.
struct SidebarVisibility: DynamicProperty {
    @AppStorage(SidebarItem.allEntries.defaultsKey, store: AppDefaults.standard)
    private var allEntries = SidebarItem.allEntries.isVisibleByDefault
    @AppStorage(SidebarItem.verificationCodes.defaultsKey, store: AppDefaults.standard)
    private var verificationCodes = SidebarItem.verificationCodes.isVisibleByDefault
    @AppStorage(SidebarItem.tags.defaultsKey, store: AppDefaults.standard)
    private var tags = SidebarItem.tags.isVisibleByDefault
    @AppStorage(SidebarItem.recycleBin.defaultsKey, store: AppDefaults.standard)
    private var recycleBin = SidebarItem.recycleBin.isVisibleByDefault

    func shows(_ item: SidebarItem) -> Bool {
        switch item {
        case .allEntries: allEntries
        case .verificationCodes: verificationCodes
        case .tags: tags
        case .recycleBin: recycleBin
        }
    }

    func binding(for item: SidebarItem) -> Binding<Bool> {
        switch item {
        case .allEntries: $allEntries
        case .verificationCodes: $verificationCodes
        case .tags: $tags
        case .recycleBin: $recycleBin
        }
    }

    /// The entry collections to list. Verification Codes stays out of a
    /// database that has none.
    @MainActor
    func collections(in viewModel: DatabaseViewModel) -> [EntryCollection] {
        EntryCollection.allCases.filter { collection in
            guard shows(collection.sidebarItem) else { return false }
            return collection == .allEntries || viewModel.entryCount(in: collection) > 0
        }
    }
}

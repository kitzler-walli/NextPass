import Foundation

/// The optional rows above a database's groups: the sidebar on Mac and iPad,
/// the top of the home list on iPhone. Each one has a switch in Settings.
enum SidebarItem: String, CaseIterable, Identifiable {
    case allEntries
    case verificationCodes
    case tags
    case recycleBin

    var id: String { rawValue }

    var defaultsKey: String { "KeeForge.sidebar.\(rawValue)" }

    var isVisibleByDefault: Bool {
        switch self {
        case .allEntries, .verificationCodes: false
        case .tags, .recycleBin: true
        }
    }

    var title: String {
        switch self {
        case .allEntries: String(localized: "All Entries")
        case .verificationCodes: String(localized: "Verification Codes")
        case .tags: String(localized: "Tags")
        case .recycleBin: String(localized: "Recycle Bin")
        }
    }

    var isVisible: Bool {
        get {
            AppDefaults.standard.object(forKey: defaultsKey) as? Bool ?? isVisibleByDefault
        }
        nonmutating set {
            AppDefaults.standard.set(newValue, forKey: defaultsKey)
        }
    }
}

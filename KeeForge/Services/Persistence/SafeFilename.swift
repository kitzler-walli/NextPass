import Foundation

/// A stored or server-supplied name used as one path component. Database
/// names come from cloud listings and from records in the App Group, so a
/// separator or a dot name in one must not steer a path somewhere else.
enum SafeFilename {
    /// Whether `name` already is exactly one path component.
    static func isSingleComponent(_ name: String) -> Bool {
        name.isEmpty == false && name != "." && name != ".."
            && name.contains("/") == false && name.contains("\0") == false
    }

    /// `name` as one path component: separators become `_`, and an empty or
    /// dot name becomes `fallback`. A legitimate name is returned unchanged.
    static func component(_ name: String, fallback: String) -> String {
        let cleaned = name
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "\0", with: "_")
        return isSingleComponent(cleaned) ? cleaned : fallback
    }
}

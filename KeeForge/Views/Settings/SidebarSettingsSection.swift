import SwiftUI

/// Settings > Display: one switch per `SidebarItem`.
struct SidebarSettingsSection: View {
    private let visibility = SidebarVisibility()

    var body: some View {
        Section {
            ForEach(SidebarItem.allCases) { item in
                Toggle(item.title, isOn: visibility.binding(for: item))
                    .accessibilityIdentifier("settings.display.sidebar.\(item.rawValue)-toggle")
            }
        } header: {
            Text("Sidebar")
        } footer: {
            Text("Choose what appears alongside your groups. A hidden Recycle Bin still collects deleted entries.")
        }
    }
}

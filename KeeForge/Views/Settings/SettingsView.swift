import SwiftUI

struct SettingsView: View {
    var viewModel: DatabaseViewModel? = nil
    /// The app's shared `DatabaseListViewModel` — the instance whose
    /// `autoFillEnabledRefreshHandler` AppRootView installed, so the
    /// per-database AutoFill toggles hit that hook.
    let listViewModel: DatabaseListViewModel
    @Environment(\.dismiss) private var dismiss

    @State private var autoLockTimeout = SettingsService.autoLockTimeout
    @State private var lockOnBackground = SettingsService.lockOnBackground
    @State private var clipboardTimeout = SettingsService.clipboardTimeout
    @State private var autoUnlockWithFaceID = SettingsService.autoUnlockWithFaceID
    @State private var showWebsiteIcons = SettingsService.showWebsiteIcons
    @State private var colorfulIcons = SettingsService.colorfulIcons
    @State private var showDatabaseUsageStats = SettingsService.showDatabaseUsageStats
    @State private var appearanceMode = SettingsService.appearanceMode
    @State private var quickAutoFillEnabled = SettingsService.quickAutoFillEnabled
    @State private var autoFillCopyTOTP = SettingsService.autoFillCopyTOTP
    @State private var sortOrder = DatabaseViewModel.savedSortOrder()
    @State private var sortAscending = DatabaseViewModel.savedSortAscending()
    @State private var cloudAccounts = CloudAccountStore.accounts
    @State private var pendingCloudAccountSignOut: CloudAccount?
    @State private var macLockPolicy = SettingsService.macLockPolicy
    @State private var blockScreenCapture = SettingsService.blockScreenCapture
    @State private var blurWhenInactive = SettingsService.blurWhenInactive
    #if os(macOS)
    @State private var selectedMacTab: MacSettingsTab = .security
    #endif

    var body: some View {
        Group {
            #if os(macOS)
            macSettingsLayout
            #else
            iosSettingsLayout
            #endif
        }
        .preferredColorScheme(preferredColorScheme)
    }

    #if os(macOS)
    /// Settings-window layout: the standard macOS tabbed settings shape,
    /// shown by the `Settings { }` scene (⌘,) and by in-app settings sheets.
    private var macSettingsLayout: some View {
        applyingChangeHandlers(macSettingsTabs)
    }

    private var macSettingsTabs: some View {
        // An explicit selection defaulting to Security keeps the window landing
        // on the first tab rather than restoring a previously selected one.
        TabView(selection: $selectedMacTab) {
            MacSecuritySettingsTab(
                autoLockTimeout: $autoLockTimeout,
                macLockPolicy: $macLockPolicy,
                clipboardTimeout: $clipboardTimeout,
                autoUnlockWithBiometrics: $autoUnlockWithFaceID,
                blockScreenCapture: $blockScreenCapture,
                blurWhenInactive: $blurWhenInactive
            )
            .frame(width: MacSettingsPane.width, height: MacSettingsPane.height)
            .tabItem {
                Label("Security", systemImage: "lock.shield")
            }
            .accessibilityIdentifier("settings.tab.security")
            .tag(MacSettingsTab.security)

            AutoFillSettingsView(
                quickAutoFillEnabled: $quickAutoFillEnabled,
                autoFillCopyTOTP: $autoFillCopyTOTP,
                listViewModel: listViewModel
            )
            .formStyle(.grouped)
            .frame(width: MacSettingsPane.width, height: MacSettingsPane.height)
            .tabItem {
                Label("AutoFill", systemImage: "text.cursor")
            }
            .accessibilityIdentifier("settings.tab.autofill")
            .tag(MacSettingsTab.autofill)

            MacDisplaySettingsTab(
                showWebsiteIcons: $showWebsiteIcons,
                colorfulIcons: $colorfulIcons,
                showDatabaseUsageStats: $showDatabaseUsageStats,
                appearanceMode: $appearanceMode,
                sortOrder: $sortOrder,
                sortAscending: $sortAscending
            )
            .frame(width: MacSettingsPane.width, height: MacSettingsPane.height)
            .tabItem {
                Label("Display", systemImage: "eye")
            }
            .accessibilityIdentifier("settings.tab.display")
            .tag(MacSettingsTab.display)

            Form {
                cloudAccountsSection
            }
            .formStyle(.grouped)
            .frame(width: MacSettingsPane.width, height: MacSettingsPane.height)
            .tabItem {
                Label("Cloud", systemImage: "icloud")
            }
            .accessibilityIdentifier("settings.tab.cloud")
            .tag(MacSettingsTab.cloud)

            NavigationStack {
                Form {
                    feedbackSection
                    AboutSectionContent()
                }
                .formStyle(.grouped)
                .accessibilityIdentifier("settings.tab.about")
            }
            .frame(width: MacSettingsPane.width, height: MacSettingsPane.height)
            .tabItem {
                Label("About", systemImage: "info.circle")
            }
            .tag(MacSettingsTab.about)
        }
    }
    #else
    private var iosSettingsLayout: some View {
        NavigationStack {
            applyingChangeHandlers(
                Form {
                    settingsNavigationSection
                    cloudAccountsSection
                    feedbackSection
                    aboutNavigationSection
                }
            )
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
    #endif

    /// Shared persistence handlers applied to both the iOS and macOS layouts.
    private func applyingChangeHandlers(_ content: some View) -> some View {
        content
            .onChange(of: autoLockTimeout) { _, newValue in
                SettingsService.autoLockTimeout = newValue
                viewModel?.resetInactivityTimer()
            }
            .onChange(of: lockOnBackground) { _, newValue in
                SettingsService.lockOnBackground = newValue
            }
            .onChange(of: macLockPolicy) { _, newValue in
                SettingsService.macLockPolicy = newValue
            }
            .onChange(of: blockScreenCapture) { _, newValue in
                SettingsService.blockScreenCapture = newValue
                #if os(macOS)
                // Tell the live screen-protection service to re-apply the
                // capture policy to already-open windows immediately.
                NotificationCenter.default.post(
                    name: ScreenProtectionService.captureBlockingDidChangeNotification,
                    object: nil
                )
                #endif
            }
            .onChange(of: blurWhenInactive) { _, newValue in
                SettingsService.blurWhenInactive = newValue
            }
            .onChange(of: clipboardTimeout) { _, newValue in
                SettingsService.clipboardTimeout = newValue
            }
            .onChange(of: autoUnlockWithFaceID) { _, newValue in
                SettingsService.autoUnlockWithFaceID = newValue
            }
            .onChange(of: autoFillCopyTOTP) { _, newValue in
                SettingsService.autoFillCopyTOTP = newValue
            }
            .onChange(of: showWebsiteIcons) { _, newValue in
                SettingsService.showWebsiteIcons = newValue
            }
            .onChange(of: colorfulIcons) { _, newValue in
                SettingsService.colorfulIcons = newValue
            }
            .onChange(of: showDatabaseUsageStats) { _, newValue in
                SettingsService.showDatabaseUsageStats = newValue
            }
            .onChange(of: appearanceMode) { _, newValue in
                SettingsService.appearanceMode = newValue
            }
            .onChange(of: quickAutoFillEnabled) { _, newValue in
                SettingsService.quickAutoFillEnabled = newValue
                if newValue {
                    // No per-database gate needed —
                    // `populateCredentialStoreIfUnlocked` re-reads the registry
                    // and no-ops for a database with AutoFill disabled. Other
                    // databases repopulate on their next unlock.
                    viewModel?.populateCredentialStoreIfUnlocked()
                } else {
                    CredentialIdentityStoreManager.clearStore()
                }
            }
            .onChange(of: sortOrder) { _, newValue in
                DatabaseViewModel.persistSortOrder(newValue)
                viewModel?.sortOrder = newValue
            }
            .onChange(of: sortAscending) { _, newValue in
                DatabaseViewModel.persistSortAscending(newValue)
                viewModel?.sortAscending = newValue
            }
            .onAppear {
                cloudAccounts = CloudAccountStore.accounts
            }
    }

    private var preferredColorScheme: ColorScheme? {
        switch appearanceMode {
        case .system:
            return nil
        case .light:
            return .light
        case .dark:
            return .dark
        }
    }

    private var settingsNavigationSection: some View {
        Section {
            NavigationLink {
                SecuritySettingsView(
                    autoLockTimeout: $autoLockTimeout,
                    lockOnBackground: $lockOnBackground,
                    clipboardTimeout: $clipboardTimeout,
                    autoUnlockWithFaceID: $autoUnlockWithFaceID
                )
            } label: {
                Label("Security", systemImage: "lock.shield")
            }
            .accessibilityIdentifier("settings.security.link")

            NavigationLink {
                AutoFillSettingsView(
                    quickAutoFillEnabled: $quickAutoFillEnabled,
                    autoFillCopyTOTP: $autoFillCopyTOTP,
                    listViewModel: listViewModel
                )
            } label: {
                Label("AutoFill", systemImage: "text.cursor")
            }
            .accessibilityIdentifier("settings.autofill.link")

            NavigationLink {
                DisplaySettingsView(
                    showWebsiteIcons: $showWebsiteIcons,
                    colorfulIcons: $colorfulIcons,
                    showDatabaseUsageStats: $showDatabaseUsageStats,
                    appearanceMode: $appearanceMode,
                    sortOrder: $sortOrder,
                    sortAscending: $sortAscending
                )
            } label: {
                Label("Display", systemImage: "eye")
            }
            .accessibilityIdentifier("settings.display.link")
        }
    }

    private var aboutNavigationSection: some View {
        Section {
            NavigationLink {
                AboutSettingsView()
            } label: {
                Label("About", systemImage: "info.circle")
            }
            .accessibilityIdentifier("settings.about.link")
        }
    }

    @ViewBuilder
    private var cloudAccountsSection: some View {
        Section {
            if cloudAccounts.isEmpty {
                Text("No cloud accounts connected")
                    .foregroundStyle(.secondary)
            } else {
                ForEach(cloudAccounts) { account in
                    HStack {
                        Label {
                            Text(account.displayName)
                        } icon: {
                            CloudProviderIcon(provider: account.providerKind)
                        }
                        .accessibilityIdentifier("settings.cloud.account.label")

                        Spacer()

                        Button("Sign Out", role: .destructive) {
                            pendingCloudAccountSignOut = account
                        }
                        .confirmationDialog(
                            "Disconnect Cloud Account?",
                            isPresented: Binding(
                                get: { pendingCloudAccountSignOut?.id == account.id },
                                set: { isPresented in
                                    if !isPresented {
                                        pendingCloudAccountSignOut = nil
                                    }
                                }
                            )
                        ) {
                            Button("Disconnect", role: .destructive) {
                                CloudProviderRegistry.provider(for: account.provider)?.signOut(accountId: account.id)
                                cloudAccounts = CloudAccountStore.accounts
                                pendingCloudAccountSignOut = nil
                            }

                            Button("Cancel", role: .cancel) {
                                pendingCloudAccountSignOut = nil
                            }
                        } message: {
                            Text("Disconnect \(account.displayName)? NextPass will keep any cached cloud databases until you remove them.")
                        }
                        .accessibilityIdentifier("settings.cloud.signout.button")
                    }
                }
            }
        } header: {
            Text("Cloud Accounts")
        } footer: {
            if cloudAccounts.isEmpty {
                Text("Add a cloud database from the database list to connect an account.")
            } else {
                Text("Signing out disconnects future syncs but keeps cached cloud databases available until you remove them.")
            }
        }
    }

    private var feedbackSection: some View {
        Section {
            if let feedbackURL = FeedbackMail.generalURL {
                Link(destination: feedbackURL) {
                    Label("Send Feedback", systemImage: "paperplane")
                }
                .accessibilityIdentifier("settings.send-feedback")
            }
        } header: {
            Text("Support")
        }
    }

}

/// Shared by the iOS Security page and the macOS Security tab.
private struct RequireAuthenticationToCopyToggle: View {
    @State private var isOn = SettingsService.requireAuthenticationToCopyPasswords

    var body: some View {
        Toggle("Require Authentication to Copy Passwords", isOn: $isOn)
            .accessibilityIdentifier("settings.require-auth-to-copy.toggle")
            .onChange(of: isOn) { _, newValue in
                SettingsService.requireAuthenticationToCopyPasswords = newValue
            }
    }
}

/// Shared by the iOS Security page and the macOS Security tab.
private struct RequireMasterPasswordSection: View {
    @State private var interval = SettingsService.quickUnlockPasswordInterval

    var body: some View {
        Section {
            Picker("Require Master Password", selection: $interval) {
                ForEach(SettingsService.QuickUnlockPasswordInterval.allCases, id: \.self) { option in
                    Text(option.title).tag(option)
                }
            }
            .accessibilityIdentifier("settings.security.require-password-picker")
            .onChange(of: interval) { _, newValue in
                QuickUnlockPolicy.select(newValue)
            }
        } footer: {
            Text("Face ID and Touch ID stop unlocking a database this long after its master password was last entered, until you enter it again. With Always, NextPass saves no unlock key and asks for the master password every time. This also applies to AutoFill.")
        }
    }
}

/// Shared by the iOS Security page and the macOS Security tab.
private struct AuthenticationGracePeriodSection: View {
    @State private var period = SettingsService.authenticationGracePeriod

    var body: some View {
        Section {
            Picker("Authentication Grace Period", selection: $period) {
                ForEach(SettingsService.AuthenticationGracePeriod.allCases, id: \.self) { option in
                    Text(option.title).tag(option)
                }
            }
            .accessibilityIdentifier("settings.security.authentication-grace-picker")
            .onChange(of: period) { _, newValue in
                SettingsService.authenticationGracePeriod = newValue
                // After the write, so every open session caps what it already granted.
                SecretAccessGate.gracePeriodSettingDidChange()
            }
        } footer: {
            Text("After you unlock a database or authenticate, passwords and protected fields can be shown and copied for this long without asking again. Locking the database ends it, and so does leaving NextPass on iPhone and iPad. AutoFill is not affected.")
        }
    }
}

/// Shared by the iOS Security page and the macOS Security tab.
private struct SearchProtectedFieldsSection: View {
    @State private var isOn = SettingsService.searchProtectedFields

    var body: some View {
        Section {
            Toggle("Search Protected Fields", isOn: $isOn)
                .accessibilityIdentifier("settings.search-protected-fields.toggle")
                .onChange(of: isOn) { _, newValue in
                    SettingsService.searchProtectedFields = newValue
                }
        } footer: {
            Text("When off, search skips a user name, URL or notes that the database marks as protected. AutoFill always finds them.")
        }
    }
}

/// Shared by the iOS Security page and the macOS Security tab.
private struct ReopenLastEntrySection: View {
    @State private var isOn = SettingsService.reopenLastEntryAfterUnlock

    var body: some View {
        Section {
            Toggle("Reopen Last Entry After Unlock", isOn: $isOn)
                .accessibilityIdentifier("settings.reopen-last-entry.toggle")
                .onChange(of: isOn) { _, newValue in
                    SettingsService.reopenLastEntryAfterUnlock = newValue
                }
        } footer: {
            Text("When you unlock a database that locked while you were viewing an entry, NextPass shows that entry again. Opening a database always starts at the top.")
        }
    }
}

private struct SecuritySettingsView: View {
    @Binding var autoLockTimeout: SettingsService.AutoLockTimeout
    @Binding var lockOnBackground: Bool
    @Binding var clipboardTimeout: SettingsService.ClipboardTimeout
    @Binding var autoUnlockWithFaceID: Bool

    var body: some View {
        Form {
            Section {
                if BiometricAutoUnlockPolicy.allowsAutomaticUnlock {
                    Toggle("Auto-Unlock with Face ID", isOn: $autoUnlockWithFaceID)
                }
                Toggle("Lock When App Goes to Background", isOn: $lockOnBackground)
                    .accessibilityIdentifier("settings.security.lock-on-background-toggle")

                Picker("Auto-Lock Timeout", selection: $autoLockTimeout) {
                    ForEach(SettingsService.AutoLockTimeout.allCases, id: \.self) { option in
                        Text(option.title).tag(option)
                    }
                }

                Picker("Clipboard Clear Timeout", selection: $clipboardTimeout) {
                    ForEach(SettingsService.ClipboardTimeout.allCases, id: \.self) { option in
                        Text(option.title).tag(option)
                    }
                }

                RequireAuthenticationToCopyToggle()
            } footer: {
                if BiometricAutoUnlockPolicy.allowsAutomaticUnlock {
                    Text("Auto-Unlock with Face ID prompts after a database is opened. When background locking is off, NextPass still uses the auto-lock timeout and locks the next time the app becomes active after that deadline has passed.")
                } else {
                    Text("When background locking is off, NextPass still uses the auto-lock timeout and locks the next time the app becomes active after that deadline has passed.")
                }
            }

            RequireMasterPasswordSection()
            AuthenticationGracePeriodSection()
            ReopenLastEntrySection()
            SearchProtectedFieldsSection()
        }
        .navigationTitle("Security")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct AutoFillSettingsView: View {
    @Binding var quickAutoFillEnabled: Bool
    @Binding var autoFillCopyTOTP: Bool
    /// The app's shared list view model (or `SettingsView`'s fallback bridge).
    /// All per-database toggles must go through its `setAutoFillEnabled` —
    /// never `DatabaseListStore` directly — so disabling does targeted
    /// identity removal and enabling republishes the open session immediately
    /// via the installed `autoFillEnabledRefreshHandler`.
    /// It also owns the system-provider state, so this screen and the database
    /// list's tip banner cannot disagree about whether AutoFill is authorized.
    let listViewModel: DatabaseListViewModel
    @State private var isClearEntriesConfirmationPresented = false
    @Environment(\.scenePhase) private var scenePhase

    private var isProviderEnabled: Bool? { listViewModel.isAutoFillProviderEnabled }

    var body: some View {
        Form {
            providerSection

            Section {
                Toggle("Quick AutoFill", isOn: $quickAutoFillEnabled)
            } footer: {
                #if os(macOS)
                Text("NextPass suggests credentials from the databases selected below when macOS offers to fill a password. Authentication is required when you choose a suggestion.")
                #else
                Text("NextPass suggests credentials from the databases selected below in the keyboard bar. Authentication is required when you tap a suggestion.")
                #endif
            }

            databasesSection

            #if os(iOS)
            // The Mac extension supplies verification codes directly. This
            // copy fallback stays iOS-only because its pasteboard expiration
            // survives the short-lived extension process there.
            Section {
                Toggle("Copy Verification Code on AutoFill", isOn: $autoFillCopyTOTP)
                    .accessibilityIdentifier("settings.autofill.copy-totp")
            } footer: {
                Text("When AutoFill fills a password, it also copies the entry's verification code for code fields iOS does not recognize. You'll confirm the fill in NextPass, and the code clears after the Clipboard Clear Timeout.")
            }
            #endif

            clearEntriesSection
            #if os(macOS)
            BrowserExtensionSettingsSection()
            #endif
        }
        #if os(iOS)
        .navigationTitle("AutoFill")
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .onAppear {
            listViewModel.reload()
        }
        .task {
            await listViewModel.refreshAutoFillStatus()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                Task { await listViewModel.refreshAutoFillStatus() }
            }
        }
    }

    private var databasesSection: some View {
        Section {
            if listViewModel.databases.isEmpty {
                Text("No databases added yet")
                    .foregroundStyle(.secondary)
            } else {
                ForEach(listViewModel.databases) { reference in
                    Toggle(
                        reference.displayName,
                        isOn: Binding(
                            get: { currentReference(for: reference).autoFillEnabled },
                            set: { listViewModel.setAutoFillEnabled($0, for: reference) }
                        )
                    )
                    .accessibilityIdentifier("settings.autofill.database-toggle.\(reference.id.uuidString)")
                }
            }
        } header: {
            Text("Databases")
        } footer: {
            VStack(alignment: .leading, spacing: 8) {
                if isProviderEnabled == false {
                    Text("These selections only take effect once NextPass is enabled as an AutoFill provider above.")
                }

                if quickAutoFillEnabled,
                   listViewModel.databases.contains(where: { $0.autoFillEnabled }) == false {
                    Text("AutoFill is on, but no databases are selected.")
                }

                #if os(macOS)
                // Gated on the store's runtime flag, not the platform: macOS
                // 26.5 reported no incremental updates, macOS 27.0.1 reports
                // them. Only the copy is macOS-specific.
                if quickAutoFillEnabled, listViewModel.isAutoFillLimitedToOneDatabase {
                    Text("macOS shows suggestions from one database at a time — whichever you unlocked most recently. Unlock another selected database to switch which entries appear.")
                }
                #endif
            }
        }
    }

    private var clearEntriesSection: some View {
        Section {
            Button("Clear AutoFill Entries", role: .destructive) {
                isClearEntriesConfirmationPresented = true
            }
            .accessibilityIdentifier("settings.autofill.clear-entries")
            .confirmationDialog(
                "Clear AutoFill Entries?",
                isPresented: $isClearEntriesConfirmationPresented
            ) {
                // Deliberately no republish of the currently open database
                // after clearing: the user asked for an empty store now.
                // Suggestions rebuild as enabled databases are next unlocked.
                Button("Clear Entries", role: .destructive) {
                    CredentialIdentityStoreManager.clearStore()
                }
                .accessibilityIdentifier("settings.autofill.clear-entries.confirm")

                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This removes all suggestions from AutoFill. Suggestions return the next time you unlock each database that has AutoFill turned on.")
            }
        }
    }

    private func currentReference(for reference: DatabaseReference) -> DatabaseReference {
        listViewModel.databases.first(where: { $0.id == reference.id }) ?? reference
    }

    private var providerSection: some View {
        Section {
            LabeledContent(providerStatusTitle, value: providerStatusText)
                .accessibilityIdentifier("settings.autofill.provider-status")
                .accessibilityValue(providerStatusText)

            // The manual route has to stay available while the provider is off:
            // the system can refuse the one-tap prompt outright, and it tears this
            // sheet down when the prompt closes, so a user it does not work for
            // otherwise has no way into Settings from inside KeeForge.
            if isProviderEnabled == false {
                Button("Turn On AutoFill") {
                    Task { await listViewModel.requestEnableAutoFill() }
                }
                .accessibilityIdentifier("settings.autofill.turn-on")
            }

            #if os(iOS)
            Button("Open iOS AutoFill Settings") {
                Task { await AutoFillStatusService.openAutoFillSettings() }
            }
            .accessibilityIdentifier("settings.autofill.open-ios-settings")
            #else
            Button("Open AutoFill Settings…") {
                Task { await AutoFillStatusService.openAutoFillSettings() }
            }
            .accessibilityIdentifier("settings.autofill.open-mac-settings")
            #endif
        } footer: {
            VStack(alignment: .leading, spacing: 8) {
                if isProviderEnabled == false {
                    #if os(macOS)
                    Text("NextPass isn't enabled as an AutoFill provider yet. Turn it on under General > AutoFill & Passwords to fill passwords in Safari and other apps.")
                    #else
                    Text("NextPass isn't enabled as an AutoFill provider yet. Turn it on to fill passwords in Safari and other apps.")

                    if listViewModel.isAutoFillEnableRequestRejected {
                        Text("The last attempt did not turn it on. Open iOS AutoFill Settings and enable NextPass there.")
                    }
                    #endif
                } else if isProviderEnabled == true {
                    Text("NextPass is enabled as an AutoFill provider.")
                }
            }
        }
    }

    /// `LabeledContent(_:value:)` takes plain `String`s, so the title and the
    /// value both have to go through the catalog explicitly — a bare literal
    /// here ships as English.
    private var providerStatusTitle: String {
        #if os(macOS)
        String(localized: "AutoFill in macOS")
        #else
        String(localized: "AutoFill in iOS")
        #endif
    }

    private var providerStatusText: String {
        guard let isProviderEnabled else { return "—" }
        return isProviderEnabled ? String(localized: "On") : String(localized: "Off")
    }
}

private struct DisplaySettingsView: View {
    @Binding var showWebsiteIcons: Bool
    @Binding var colorfulIcons: Bool
    @Binding var showDatabaseUsageStats: Bool
    @Binding var appearanceMode: SettingsService.AppearanceMode
    @Binding var sortOrder: DatabaseViewModel.SortOrder
    @Binding var sortAscending: Bool

    var body: some View {
        Form {
            themeSection
            privacySection
            displaySection
            SidebarSettingsSection()
            sortSection

            if showWebsiteIcons {
                Section {
                    Button("Clear Favicon Cache", role: .destructive) {
                        FaviconService.clearCache()
                    }
                    .accessibilityIdentifier("settings.display.clear-favicon-cache")
                }
            }
        }
        .navigationTitle("Display")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var themeSection: some View {
        Section {
            Picker("Theme", selection: $appearanceMode) {
                ForEach(SettingsService.AppearanceMode.allCases, id: \.self) { mode in
                    Text(mode.title).tag(mode)
                }
            }
            .accessibilityIdentifier("settings.display.theme-picker")
        }
    }

    private var privacySection: some View {
        Section {
            Toggle("Show Usage Stats in Database List", isOn: $showDatabaseUsageStats)
                .accessibilityIdentifier("settings.display.usage-stats-toggle")
        } header: {
            Text("Privacy")
        } footer: {
            Text("When off, NextPass hides last-opened activity from the locked database list.")
        }
    }

    private var displaySection: some View {
        Section {
            Toggle("Colorful Icons", isOn: $colorfulIcons)
                .accessibilityIdentifier("settings.display.colorful-icons-toggle")

            Toggle("Download Website Favicons", isOn: $showWebsiteIcons)
                .accessibilityIdentifier("settings.display.favicons-toggle")
        } header: {
            Text("Display")
        } footer: {
            if showWebsiteIcons {
                Text("Fetches icons from DuckDuckGo. Only the website domain is sent.")
            }
        }
    }

    private var sortSection: some View {
        Section("Entry List") {
            Picker("Default Sort Order", selection: $sortOrder) {
                ForEach(DatabaseViewModel.SortOrder.allCases, id: \.self) { order in
                    Text(order.title).tag(order)
                }
            }

            Picker("Sort Direction", selection: $sortAscending) {
                Text("Ascending").tag(true)
                Text("Descending").tag(false)
            }
        }
    }
}

private struct AboutSettingsView: View {
    var body: some View {
        Form {
            AboutSectionContent()
        }
        .navigationTitle("About")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct AboutSectionContent: View {
    var body: some View {
        aboutSection
    }

    @ViewBuilder
    private var aboutSection: some View {
        Section("About") {
            LabeledContent("App", value: "NextPass")

            LabeledContent("Version", value: appVersion)

            if let supportURL = FeedbackMail.url(subject: String(localized: "NextPass Support"), body: "") {
                Link(destination: supportURL) {
                    Label("Contact Support", systemImage: "envelope")
                }
            }

            NavigationLink {
                LicenseAndSourceView()
            } label: {
                Label("License & Source Code", systemImage: "scroll")
            }
            .accessibilityIdentifier("settings.about.license")

            NavigationLink {
                AcknowledgmentsView()
            } label: {
                Label("Acknowledgments", systemImage: "doc.text")
            }
        }

        Section {
            Text(verbatim: ProjectNotice.summary)
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }

    private var appVersion: String {
        let bundle = Bundle.main
        let version = bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "–"
        let commit = bundle.object(forInfoDictionaryKey: "GITCommitHash") as? String
        let trimmedCommit = commit?.trimmingCharacters(in: .whitespacesAndNewlines)
        let displayCommit = if let trimmedCommit, trimmedCommit.isEmpty == false {
            trimmedCommit
        } else {
            "dev"
        }
        return "\(version) (\(displayCommit))"
    }
}

#if os(macOS)

// MARK: - macOS settings tabs

/// Identifies each settings tab so the window can default to Security instead
/// of restoring whichever tab was open last.
private enum MacSettingsTab: Hashable {
    case security, autofill, display, cloud, about
}

/// The size every settings tab is pinned to.
///
/// Fixed, not a minimum: a settings window sizes itself to its widest tab, and
/// each `Form` footer wants a full line for its paragraph, so a free-sizing
/// window opens far wider than any Mac settings window — leaving every label an
/// arm's length from its control. One size for all tabs also keeps the window
/// from resizing under the pointer as the user moves between them.
private enum MacSettingsPane {
    static let width: CGFloat = 540
    static let height: CGFloat = 520
}

private struct MacSecuritySettingsTab: View {
    @Binding var autoLockTimeout: SettingsService.AutoLockTimeout
    @Binding var macLockPolicy: SettingsService.MacLockPolicy
    @Binding var clipboardTimeout: SettingsService.ClipboardTimeout
    @Binding var autoUnlockWithBiometrics: Bool
    @Binding var blockScreenCapture: Bool
    @Binding var blurWhenInactive: Bool

    var body: some View {
        Form {
            Section {
                Picker("Lock Automatically", selection: $macLockPolicy) {
                    ForEach(SettingsService.MacLockPolicy.allCases, id: \.self) { policy in
                        Text(policy.title).tag(policy)
                    }
                }
                .accessibilityIdentifier("settings.lock-policy.picker")

                Picker("Auto-Lock Timeout", selection: $autoLockTimeout) {
                    ForEach(SettingsService.AutoLockTimeout.allCases, id: \.self) { option in
                        Text(option.title).tag(option)
                    }
                }

                // Governs the AutoFill extension only; the app's unlock screen
                // always listens for Touch ID inline (`MacInlineTouchIDSession`).
                if BiometricService.isAvailable {
                    Toggle("Unlock AutoFill with Touch ID", isOn: $autoUnlockWithBiometrics)
                }
            } footer: {
                Text("NextPass always locks on screen lock, screensaver, system sleep, and user switching. The stricter option also locks whenever another app becomes active.")

                if BiometricService.isAvailable {
                    Text("While NextPass is in front, its unlock screen waits for Touch ID — just place your finger on the sensor. AutoFill can unlock with Touch ID on its own.")
                }
            }

            RequireMasterPasswordSection()
            AuthenticationGracePeriodSection()
            ReopenLastEntrySection()
            SearchProtectedFieldsSection()

            #if KEEFORGE_AUTO_TYPE
            AutoTypeSettingsSection()
            #endif

            Section {
                Toggle("Block Screen Capture", isOn: $blockScreenCapture)
                    .accessibilityIdentifier("settings.block-screen-capture.toggle")
                Toggle("Blur Windows When Inactive", isOn: $blurWhenInactive)
                    .accessibilityIdentifier("settings.blur-when-inactive.toggle")
            } header: {
                Text("Screen Privacy")
            } footer: {
                Text("Block Screen Capture asks macOS to exclude NextPass's windows from screenshots and screen recordings. This is best-effort: on macOS 15 and later, ScreenCaptureKit-based recorders can capture the window anyway. When it works, a screenshot of NextPass comes out black or fails — that is the protection doing its job. Blur Windows When Inactive hides NextPass's windows behind frosted glass whenever another app is in front.")
            }

            Section {
                Picker("Clipboard Clear Timeout", selection: $clipboardTimeout) {
                    ForEach(SettingsService.ClipboardTimeout.allCases, id: \.self) { option in
                        Text(option.title).tag(option)
                    }
                }

                RequireAuthenticationToCopyToggle()
            } header: {
                Text("Clipboard")
            } footer: {
                Text("Copied values are cleared after this timeout (unless you copied something else since) and are hidden from clipboard-manager apps. Unlike iOS, macOS cannot exclude copies from Handoff's Universal Clipboard, so a copied password may briefly appear on your other devices' clipboards.")
            }
        }
        .formStyle(.grouped)
    }
}

private struct MacDisplaySettingsTab: View {
    @Binding var showWebsiteIcons: Bool
    @Binding var colorfulIcons: Bool
    @Binding var showDatabaseUsageStats: Bool
    @Binding var appearanceMode: SettingsService.AppearanceMode
    @Binding var sortOrder: DatabaseViewModel.SortOrder
    @Binding var sortAscending: Bool

    var body: some View {
        Form {
            Section {
                Picker("Theme", selection: $appearanceMode) {
                    ForEach(SettingsService.AppearanceMode.allCases, id: \.self) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                .accessibilityIdentifier("settings.display.theme-picker")
            }

            Section {
                Toggle("Show Usage Stats in Database List", isOn: $showDatabaseUsageStats)
                    .accessibilityIdentifier("settings.display.usage-stats-toggle")

                Toggle("Colorful Icons", isOn: $colorfulIcons)
                    .accessibilityIdentifier("settings.display.colorful-icons-toggle")

                Toggle("Download Website Favicons", isOn: $showWebsiteIcons)
                    .accessibilityIdentifier("settings.display.favicons-toggle")
            } footer: {
                if showWebsiteIcons {
                    Text("Fetches icons from DuckDuckGo. Only the website domain is sent.")
                }
            }

            SidebarSettingsSection()

            Section("Entry List") {
                Picker("Default Sort Order", selection: $sortOrder) {
                    ForEach(DatabaseViewModel.SortOrder.allCases, id: \.self) { order in
                        Text(order.title).tag(order)
                    }
                }

                Picker("Sort Direction", selection: $sortAscending) {
                    Text("Ascending").tag(true)
                    Text("Descending").tag(false)
                }
            }

            if showWebsiteIcons {
                Section {
                    Button("Clear Favicon Cache", role: .destructive) {
                        FaviconService.clearCache()
                    }
                    .accessibilityIdentifier("settings.display.clear-favicon-cache")
                }
            }
        }
        .formStyle(.grouped)
    }
}

#endif

#if os(macOS) && KEEFORGE_AUTO_TYPE
/// Settings ▸ Security row: the permission's state, with the same two actions.
private struct AutoTypeSettingsSection: View {
    private let permission = AutoTypePermission()
    @State private var isGranted = false
    @State private var alwaysAsk = SettingsService.autoTypeAlwaysAsk

    var body: some View {
        Section {
            AutoTypeHotkeyRecorder()
                .accessibilityIdentifier("settings.auto-type.hotkey")

            Toggle("Always Ask Before Typing", isOn: $alwaysAsk)
                .accessibilityIdentifier("settings.auto-type.always-ask")
                .onChange(of: alwaysAsk) { _, newValue in
                    SettingsService.autoTypeAlwaysAsk = newValue
                }

            LabeledContent("Typing Permission") {
                Text(isGranted ? String(localized: "Allowed") : String(localized: "Not Allowed"))
                    .foregroundStyle(isGranted ? .primary : .secondary)
            }
            .accessibilityIdentifier("settings.auto-type.permission-status")

            if isGranted == false {
                HStack {
                    if permission.requiresManualGrant == false {
                        Button("Allow Typing…") {
                            isGranted = permission.request()
                        }
                        .accessibilityIdentifier("settings.auto-type.grant")
                    }

                    Button("Open System Settings") {
                        permission.openSystemSettings()
                    }
                    .accessibilityIdentifier("settings.auto-type.open-settings")
                }
            }
        } header: {
            Text("Auto-Type")
        } footer: {
            if permission.requiresManualGrant {
                Text("Perform Auto-Type (⇧⌘V) types the selected entry's username and password into the app you were using. macOS lists the permission under Privacy & Security ▸ System & App Protection Override; add NextPass there with + and choose Override System Protections. The receiving app, and any app that monitors keyboard input, sees the typed characters.")
            } else {
                Text("Perform Auto-Type (⇧⌘V) types the selected entry's username and password into the app you were using. macOS lists the permission under Privacy & Security ▸ Accessibility. The receiving app, and any app that monitors keyboard input, sees the typed characters.")
            }
            Text("Press the hotkey in any app to type an entry that matches it. The picker shows entry titles and user names above that app; turn off Always Ask to type a single match right away.")
        }
        .onAppear { isGranted = permission.isGranted }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            isGranted = permission.isGranted
        }
    }
}
#endif

#if os(macOS)
/// Browsers the NextPass extension was allowed in; see
/// `KeeForge/Services/BrowserBridge`.
private struct BrowserExtensionSettingsSection: View {
    @State private var isEnabled = SettingsService.browserExtensionEnabled
    @State private var pairings = BrowserBridgePairingStore().pairings

    var body: some View {
        Section {
            Toggle("Allow Browser Extension", isOn: $isEnabled)
                .accessibilityIdentifier("settings.browser.enabled")
                .onChange(of: isEnabled) { _, newValue in
                    SettingsService.browserExtensionEnabled = newValue
                    NotificationCenter.default.post(name: BrowserBridgeConnector.settingDidChangeNotification, object: nil)
                }

            if pairings.isEmpty {
                Text("No browsers connected.")
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("settings.browser.none")
            }
            ForEach(pairings) { pairing in
                let name = pairing.browserName.isEmpty ? String(localized: "Browser") : pairing.browserName
                LabeledContent {
                    Button("Remove", role: .destructive) {
                        BrowserBridgePairingStore().remove(pairing)
                    }
                    .accessibilityLabel(Text("Remove \(name)"))
                    .accessibilityIdentifier("settings.browser.remove")
                } label: {
                    Text(name)
                    Text("ID \(pairing.shortID) · Connected \(pairing.pairedAt.formatted(date: .abbreviated, time: .shortened))")
                    if let lastUsedAt = pairing.lastUsedAt {
                        Text("Last used \(lastUsedAt.formatted(.relative(presentation: .named)))")
                    }
                }
                .accessibilityIdentifier("settings.browser.pairing")
            }
        } header: {
            Text("Browser Extension")
        } footer: {
            Text("Lets the NextPass extension for Brave and Chrome connect while NextPass is running. The first time, NextPass shows a code that must match the one in the browser before you allow it. When this is off, NextPass does not listen for the extension at all.")
        }
        .onReceive(NotificationCenter.default.publisher(for: BrowserBridgePairingStore.didChangeNotification)) { _ in
            pairings = BrowserBridgePairingStore().pairings
        }
    }
}
#endif

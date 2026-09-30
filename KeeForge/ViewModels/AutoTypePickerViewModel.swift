#if os(macOS) && KEEFORGE_AUTO_TYPE
import Foundation

/// The global Auto-Type hotkey: capture the frontmost app, match entries
/// against it, and either type straight away or show the picker. A press while
/// every database is locked waits for the unlock, then resumes for the same app.
@MainActor @Observable
final class AutoTypePickerViewModel {
    struct Environment {
        var ownProcessIdentifier: pid_t
        var frontmostApplication: @MainActor () -> AutoTypeTarget?
        var isRunning: @MainActor (AutoTypeTarget) -> Bool
        var unlockedDatabases: @MainActor () -> [AutoTypeDatabase]
        var alwaysAsk: @MainActor () -> Bool
        /// Brings NextPass to its unlock screen.
        var presentForUnlock: @MainActor () -> Void
        var setPickerVisible: @MainActor (Bool) -> Void
        var type: @MainActor (AutoTypeCandidate, AutoTypeTarget) -> Void
        var presentFailure: @MainActor (AutoTypeFailure) -> Void
        var beep: @MainActor () -> Void
        var now: @MainActor () -> Date
    }

    /// A request parked behind the unlock screen is dropped after this long,
    /// so a much later unlock never pops a picker for a forgotten press.
    static let pendingLifetime: TimeInterval = 120

    /// The app the open picker types into; `nil` while the picker is closed.
    private(set) var target: AutoTypeTarget?
    private(set) var rows: [AutoTypeCandidate] = []
    /// How many of `rows` are matches; the rest were found by searching.
    private(set) var matchRowCount = 0
    private(set) var selectedIndex = 0
    var query = "" {
        didSet { refreshRows() }
    }

    @ObservationIgnored private let environment: Environment
    @ObservationIgnored private var matches: [AutoTypeCandidate] = []
    @ObservationIgnored private var databases: [AutoTypeDatabase] = []
    @ObservationIgnored private var pendingRequest: (target: AutoTypeTarget, date: Date)?

    init(environment: Environment) {
        self.environment = environment
    }

    var isPresented: Bool {
        target != nil
    }

    var hasPendingRequest: Bool {
        pendingRequest != nil
    }

    func handleHotkey() {
        guard let target = environment.frontmostApplication(),
              target.processIdentifier != environment.ownProcessIdentifier else {
            return environment.beep()
        }
        let databases = environment.unlockedDatabases()
        guard databases.isEmpty == false else {
            pendingRequest = (target, environment.now())
            environment.presentForUnlock()
            return
        }
        open(for: target, databases: databases)
    }

    /// Called whenever a database finishes unlocking.
    func databaseDidUnlock() {
        guard let pendingRequest else { return }
        self.pendingRequest = nil
        guard environment.now().timeIntervalSince(pendingRequest.date) <= Self.pendingLifetime else { return }
        guard environment.isRunning(pendingRequest.target) else {
            return environment.presentFailure(.targetQuit)
        }
        let databases = environment.unlockedDatabases()
        guard databases.isEmpty == false else { return }
        open(for: pendingRequest.target, databases: databases, forcePicker: true)
    }

    /// Called when the unlock screen is left without unlocking.
    func unlockDidCancel() {
        pendingRequest = nil
    }

    func moveSelection(by offset: Int) {
        guard rows.isEmpty == false else { return }
        selectedIndex = min(max(selectedIndex + offset, 0), rows.count - 1)
    }

    func select(_ index: Int) {
        guard rows.indices.contains(index) else { return }
        selectedIndex = index
    }

    func confirm() {
        choose(selectedIndex)
    }

    func choose(_ index: Int) {
        guard let target, rows.indices.contains(index) else { return }
        let candidate = rows[index]
        close()
        guard environment.isRunning(target) else {
            return environment.presentFailure(.targetQuit)
        }
        environment.type(candidate, target)
    }

    func cancel() {
        close()
    }

    /// After an unlock the picker always shows: NextPass is in front by then,
    /// and typing straight away would surprise the user.
    private func open(for target: AutoTypeTarget, databases: [AutoTypeDatabase], forcePicker: Bool = false) {
        let matches = AutoTypeMatcher.matches(for: target, in: databases, now: environment.now())
        if forcePicker == false, matches.count == 1, environment.alwaysAsk() == false, let match = matches.first {
            close()
            return environment.type(match, target)
        }
        self.databases = databases
        self.matches = matches
        self.target = target
        query = ""
        environment.setPickerVisible(true)
    }

    private func close() {
        let wasPresented = isPresented
        target = nil
        matches = []
        databases = []
        query = ""
        if wasPresented {
            environment.setPickerVisible(false)
        }
    }

    private func refreshRows() {
        let filtered = query.isEmpty ? matches : matches.filter { $0.contains(query) }
        let others = AutoTypeMatcher.search(
            query,
            in: databases,
            excluding: Set(matches.map(\.entryKey)),
            now: environment.now()
        )
        rows = filtered + others
        matchRowCount = filtered.count
        selectedIndex = 0
    }
}
#endif

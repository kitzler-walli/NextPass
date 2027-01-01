#if os(macOS) && KEEFORGE_AUTO_TYPE
import Foundation
import Observation

/// The entry editor's Auto-Type section. Its `payload` is `nil` while the
/// normalized form matches what the entry had, so an untouched form leaves
/// `<AutoType>` — including a copy the parser kept opaque — alone.
@MainActor @Observable
final class EntryAutoTypeForm {
    enum SequenceMode: Hashable {
        case inherited
        case custom
    }

    struct Association: Identifiable, Equatable {
        let id: UUID
        var pattern: String
        var sequence: String

        init(id: UUID = UUID(), pattern: String = "", sequence: String = "") {
            self.id = id
            self.pattern = pattern
            self.sequence = sequence
        }
    }

    var isEnabled: Bool
    private var usesCustomSequence: Bool
    var customSequence: String
    var associations: [Association]

    /// What the entry types when it has no sequence of its own, shown as the
    /// starting point when the user switches to a custom sequence. The editor
    /// keeps it current, since it depends on the group and the fields.
    var inheritedSequence = EntryAutoTypeForm.builtInSequence(username: "", hasPassword: false)
    /// The source `<AutoType>` holds something this form cannot represent
    /// and is preserved as-is. The form shows defaults, and saving any change
    /// here replaces the preserved element.
    let hasPreservedUnmodeledSettings: Bool

    private let baseline: EntryAutoTypePayload

    /// `seed` fills the form; `baseline` is what the saved entry has, `nil`
    /// for a new one. A duplicate seeds from its source against no baseline,
    /// so the copy carries the source's settings.
    init(seed: KPAutoType? = nil, baseline: KPAutoType? = nil, hasPreservedUnmodeledSettings: Bool = false) {
        self.baseline = baseline.map(EntryAutoTypePayload.init) ?? EntryAutoTypePayload()
        let seed = seed.map(EntryAutoTypePayload.init) ?? EntryAutoTypePayload()
        isEnabled = seed.enabled
        let ownSequence = seed.defaultSequence ?? ""
        usesCustomSequence = ownSequence.isEmpty == false
        customSequence = ownSequence
        associations = seed.associations.map {
            Association(pattern: $0.window, sequence: $0.keystrokeSequence)
        }
        self.hasPreservedUnmodeledSettings = hasPreservedUnmodeledSettings
    }

    convenience init(editing entry: KPEntry) {
        self.init(
            seed: entry.autoType,
            baseline: entry.autoType,
            hasPreservedUnmodeledSettings: entry.autoType == nil
                && entry.unknownXML.nodes.contains { $0.path.isEmpty && $0.elementName == "AutoType" }
        )
    }

    /// Switching to a custom sequence with nothing typed yet starts from the
    /// sequence the entry currently inherits.
    var sequenceMode: SequenceMode {
        get { usesCustomSequence ? .custom : .inherited }
        set {
            usesCustomSequence = newValue == .custom
            if usesCustomSequence, customSequence.isEmpty {
                customSequence = inheritedSequence
            }
        }
    }

    var sequenceError: String? {
        guard usesCustomSequence else { return nil }
        return Self.validationMessage(for: customSequence)
    }

    func associationError(for association: Association) -> String? {
        Self.validationMessage(for: association.sequence)
    }

    var hasErrors: Bool {
        sequenceError != nil || associations.contains { associationError(for: $0) != nil }
    }

    var isDirty: Bool {
        normalizedPayload != baseline
    }

    func addAssociation() {
        associations.append(Association())
    }

    func removeAssociation(id: UUID) {
        associations.removeAll { $0.id == id }
    }

    func moveAssociations(fromOffsets source: IndexSet, toOffset destination: Int) {
        associations.move(fromOffsets: source, toOffset: destination)
    }

    /// What to write into the entry save; `nil` leaves `<AutoType>` as it is.
    var payload: EntryAutoTypePayload? {
        isDirty ? normalizedPayload : nil
    }

    /// Rows without a pattern are dropped: KeePass would never match them.
    /// Obfuscation is not editable and is carried over.
    private var normalizedPayload: EntryAutoTypePayload {
        let defaultSequence: String?
        if usesCustomSequence, customSequence.isEmpty == false {
            defaultSequence = customSequence
        } else {
            defaultSequence = baseline.defaultSequence?.isEmpty == true ? "" : nil
        }
        return EntryAutoTypePayload(
            enabled: isEnabled,
            dataTransferObfuscation: baseline.dataTransferObfuscation,
            defaultSequence: defaultSequence,
            associations: associations
                .filter { $0.pattern.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false }
                .map { EntryAutoTypePayload.Association(window: $0.pattern, keystrokeSequence: $0.sequence) }
        )
    }

    /// The text of `AutoTypeSequence.defaultSequence(for:)`; an entry with
    /// neither field starts from KeePassXC's full default.
    nonisolated static func builtInSequence(username: String, hasPassword: Bool) -> String {
        switch (username.isEmpty == false, hasPassword) {
        case (false, true): "{PASSWORD}{ENTER}"
        case (true, false): "{USERNAME}{ENTER}"
        default: "{USERNAME}{TAB}{PASSWORD}{ENTER}"
        }
    }

    /// An empty sequence is valid: it means "inherit".
    static func validationMessage(for sequence: String) -> String? {
        guard sequence.isEmpty == false else { return nil }
        do {
            _ = try AutoTypeSequenceParser.parse(sequence)
            return nil
        } catch {
            return error.message
        }
    }
}

/// The group editor's Auto-Type rows: `<EnableAutoType>` as Inherit / On /
/// Off and an optional `<DefaultAutoTypeSequence>`. A part the user leaves
/// alone replays its stored value, including "no element at all".
@MainActor @Observable
final class GroupAutoTypeForm {
    enum Mode: Hashable {
        case inherit
        case on
        case off
    }

    var mode: Mode
    var defaultSequence: String

    private let originalMode: Mode
    private let originalEnabled: InheritableBoolPayload?
    private let originalSequence: String?

    init(group: KPGroup) {
        let mode: Mode = switch group.autoTypeEnabled {
        case .enabled: .on
        case .disabled: .off
        case .inherit, .none: .inherit
        }
        self.mode = mode
        originalMode = mode
        originalEnabled = switch group.autoTypeEnabled {
        case .none: nil
        case .inherit: .inherit
        case .enabled: .enabled
        case .disabled: .disabled
        }
        originalSequence = group.defaultAutoTypeSequence
        defaultSequence = group.defaultAutoTypeSequence ?? ""
    }

    var sequenceError: String? {
        EntryAutoTypeForm.validationMessage(for: defaultSequence)
    }

    var isDirty: Bool {
        mode != originalMode || defaultSequence != (originalSequence ?? "")
    }

    /// `nil` while untouched. Clearing the sequence removes the element.
    var payload: GroupAutoTypePayload? {
        guard isDirty else { return nil }
        let enabled: InheritableBoolPayload? = if mode == originalMode {
            originalEnabled
        } else {
            switch mode {
            case .inherit: .inherit
            case .on: .enabled
            case .off: .disabled
            }
        }
        let sequence: String? = if defaultSequence == (originalSequence ?? "") {
            originalSequence
        } else {
            defaultSequence.isEmpty ? nil : defaultSequence
        }
        return GroupAutoTypePayload(defaultSequence: sequence, enabled: enabled)
    }
}
#endif

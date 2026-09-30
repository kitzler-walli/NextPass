#if os(macOS) && KEEFORGE_AUTO_TYPE
import SwiftUI

/// The entry editor's Auto-Type sections: the enable switch and sequence,
/// then the app associations.
struct EntryAutoTypeSection: View {
    @Bindable var form: EntryAutoTypeForm
    let inheritedSequence: String

    var body: some View {
        Section {
            Toggle("Enable Auto-Type", isOn: $form.isEnabled)
                .accessibilityIdentifier("entry-edit.auto-type.enabled")

            if form.hasPreservedUnmodeledSettings {
                Text("This entry's Auto-Type settings include options NextPass can't edit. They're kept unless you change something here.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Picker("Sequence", selection: $form.sequenceMode) {
                Text("Use group default").tag(EntryAutoTypeForm.SequenceMode.inherited)
                Text("Custom sequence").tag(EntryAutoTypeForm.SequenceMode.custom)
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("entry-edit.auto-type.mode")

            switch form.sequenceMode {
            case .inherited:
                Text(verbatim: form.inheritedSequence)
                    .font(.body.monospaced())
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            case .custom:
                VStack(alignment: .leading, spacing: 6) {
                    TextField("Sequence", text: $form.customSequence)
                        .font(.body.monospaced())
                        .autocorrectionDisabled()
                        .macLabelsHidden()
                        .macFormFieldStyle()
                        .accessibilityIdentifier("entry-edit.auto-type.sequence")

                    AutoTypeSequenceErrorText(
                        message: form.sequenceError,
                        identifier: "entry-edit.auto-type.sequence-error"
                    )
                }
            }
        } header: {
            HStack {
                Text("Auto-Type")
                Spacer()
                AutoTypeSequenceHelpButton(identifier: "entry-edit.auto-type.help")
            }
        }
        .onChange(of: inheritedSequence, initial: true) { _, sequence in
            form.inheritedSequence = sequence
        }

        Section {
            ForEach(Array(form.associations.enumerated()), id: \.element.id) { index, association in
                AutoTypeAssociationRow(form: form, association: association, index: index)
            }
            .onMove { form.moveAssociations(fromOffsets: $0, toOffset: $1) }

            Button {
                form.addAssociation()
            } label: {
                Label("Add Association", systemImage: "plus")
            }
            .buttonStyle(.borderless)
            .accessibilityIdentifier("entry-edit.auto-type.association-add")
        } header: {
            Text("Associations")
        } footer: {
            Text("NextPass matches these patterns against app names, not window titles. Patterns from other KeePass apps are kept as they are. An empty sequence uses the entry's sequence.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

/// One association: pattern and optional sequence. A single concrete row
/// type, as `.onMove` requires.
private struct AutoTypeAssociationRow: View {
    let form: EntryAutoTypeForm
    let association: EntryAutoTypeForm.Association
    let index: Int

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            VStack(alignment: .leading, spacing: 6) {
                TextField(
                    "App Name or Pattern",
                    text: binding(\.pattern),
                    prompt: Text("App name or pattern, e.g. *Remote Desktop*")
                )
                .autocorrectionDisabled()
                .accessibilityIdentifier("entry-edit.auto-type.association.\(index).pattern")

                TextField(
                    "Sequence",
                    text: binding(\.sequence),
                    prompt: Text("Sequence (optional)")
                )
                .font(.body.monospaced())
                .autocorrectionDisabled()
                .accessibilityIdentifier("entry-edit.auto-type.association.\(index).sequence")

                AutoTypeSequenceErrorText(
                    message: form.associationError(for: association),
                    identifier: "entry-edit.auto-type.association.\(index).sequence-error"
                )
            }
            .macLabelsHidden()
            .macFormFieldStyle()

            Button(role: .destructive) {
                form.removeAssociation(id: association.id)
            } label: {
                Image(systemName: "minus.circle.fill")
                    .foregroundStyle(.red)
            }
            .buttonStyle(.borderless)
            .padding(.top, 4)
            .accessibilityLabel("Delete Association")
            .accessibilityIdentifier("entry-edit.auto-type.association.\(index).delete")
            .macHelp(String(localized: "Delete Association"))
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("entry-edit.auto-type.association.\(index)")
    }

    /// Looks the row up by id on every access, so an edit never lands on a
    /// neighbour after a reorder or delete.
    private func binding(_ keyPath: WritableKeyPath<EntryAutoTypeForm.Association, String>) -> Binding<String> {
        let id = association.id
        return Binding(
            get: { form.associations.first { $0.id == id }?[keyPath: keyPath] ?? "" },
            set: { newValue in
                guard let position = form.associations.firstIndex(where: { $0.id == id }) else { return }
                form.associations[position][keyPath: keyPath] = newValue
            }
        )
    }
}

/// The group editor's Auto-Type section.
struct GroupAutoTypeSection: View {
    @Bindable var form: GroupAutoTypeForm

    var body: some View {
        Section {
            Picker("Auto-Type", selection: $form.mode) {
                Text("Inherit").tag(GroupAutoTypeForm.Mode.inherit)
                Text("On").tag(GroupAutoTypeForm.Mode.on)
                Text("Off").tag(GroupAutoTypeForm.Mode.off)
            }
            .accessibilityIdentifier("group-edit.auto-type.mode")

            VStack(alignment: .leading, spacing: 6) {
                Text("Default Sequence")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                TextField(
                    "Default Sequence",
                    text: $form.defaultSequence,
                    prompt: Text("Inherited from the parent group")
                )
                .font(.body.monospaced())
                .autocorrectionDisabled()
                .macLabelsHidden()
                .macFormFieldStyle()
                .accessibilityIdentifier("group-edit.auto-type.sequence")

                AutoTypeSequenceErrorText(
                    message: form.sequenceError,
                    identifier: "group-edit.auto-type.sequence-error"
                )
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 2)
        } header: {
            HStack {
                Text("Auto-Type")
                Spacer()
                AutoTypeSequenceHelpButton(identifier: "group-edit.auto-type.help")
            }
        }
    }
}

private struct AutoTypeSequenceErrorText: View {
    let message: String?
    let identifier: String

    var body: some View {
        if let message {
            Text(message)
                .font(.caption)
                .foregroundStyle(.red)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier(identifier)
        }
    }
}

private struct AutoTypeSequenceHelpButton: View {
    let identifier: String
    @State private var isShowingHelp = false

    var body: some View {
        Button {
            isShowingHelp.toggle()
        } label: {
            Image(systemName: "questionmark.circle")
        }
        .buttonStyle(.borderless)
        .accessibilityLabel("Sequence Reference")
        .accessibilityIdentifier(identifier)
        .macHelp(String(localized: "Sequence Reference"))
        .popover(isPresented: $isShowingHelp, arrowEdge: .bottom) {
            AutoTypeSequenceHelpView()
        }
    }
}

/// The placeholders and modifiers `AutoTypeSequenceParser` accepts.
struct AutoTypeSequenceHelpView: View {
    private struct Item: Identifiable {
        let code: String
        let meaning: LocalizedStringResource
        var id: String { code }
    }

    private let items: [Item] = [
        Item(code: "{USERNAME}", meaning: "Username"),
        Item(code: "{PASSWORD}", meaning: "Password"),
        Item(code: "{TITLE}", meaning: "Title"),
        Item(code: "{URL}", meaning: "URL"),
        Item(code: "{NOTES}", meaning: "Notes"),
        Item(code: "{TOTP}", meaning: "Verification code"),
        Item(code: "{S:Name}", meaning: "The custom field “Name”"),
        Item(code: "{TAB} {ENTER} {SPACE}", meaning: "Tab, Return, and Space"),
        Item(code: "{BS} {DEL} {INS} {ESC}", meaning: "Backspace, Delete, Insert, and Escape"),
        Item(code: "{UP} {DOWN} {LEFT} {RIGHT}", meaning: "Arrow keys"),
        Item(code: "{HOME} {END} {PGUP} {PGDN}", meaning: "Navigation keys"),
        Item(code: "{F1} … {F16}", meaning: "Function keys"),
        Item(code: "{TAB 3}", meaning: "Press a key several times"),
        Item(code: "{DELAY 500}", meaning: "Wait, in milliseconds"),
        Item(code: "{DELAY=50}", meaning: "Time between keys, in milliseconds"),
        Item(code: "{CLEARFIELD}", meaning: "Clear the field"),
        Item(code: "~", meaning: "Return"),
        Item(code: "+ ^ % #", meaning: "Hold Shift, Control, Option, or Command (#) for the next key"),
        Item(code: "{+} {^} {%} {~} {#} {{} {}}", meaning: "Type the symbol itself"),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Sequence Reference")
                .font(.headline)

            Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 16, verticalSpacing: 6) {
                ForEach(items) { item in
                    GridRow {
                        Text(verbatim: item.code)
                            .font(.callout.monospaced())
                            .textSelection(.enabled)
                        Text(item.meaning)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
        .padding(16)
        .frame(width: 520)
    }
}
#endif

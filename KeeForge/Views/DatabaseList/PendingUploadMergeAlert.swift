import SwiftUI

/// The outcome of merging conflicted pending AutoFill uploads on unlock, with
/// the entries the merge touched. A sibling of `SaveConflictAlert`, held back
/// while any of its alerts is up.
struct PendingUploadMergeAlertModifier: ViewModifier {
    @Bindable var viewModel: DatabaseViewModel
    @State private var exportRequest: DatabaseExportRequest?
    @State private var isConfirmingDiscard = false

    func body(content: Content) -> some View {
        content
            .alert(
                "AutoFill Change Merged",
                isPresented: Binding(
                    get: { mergedMessage != nil && isClearOfSaveConflictAlerts },
                    set: { _ in }
                )
            ) {
                Button("OK") {
                    viewModel.acknowledgePendingUploadMergeNotice()
                }
                .accessibilityIdentifier("pending-merge-summary.ok")
            } message: {
                Text(mergedMessage ?? "")
            }
            .alert(
                "Couldn’t Merge AutoFill Change",
                isPresented: Binding(
                    get: { blocked != nil && isClearOfSaveConflictAlerts },
                    set: { _ in }
                )
            ) {
                if blocked?.canExport == true {
                    Button(DatabaseExportLabels.currentCopy) {
                        let reference = viewModel.databaseReference
                        viewModel.acknowledgePendingUploadMergeNotice()
                        // Presented while this alert is still dismissing, the
                        // exporter would be dropped.
                        Task { @MainActor in
                            try? await Task.sleep(for: .milliseconds(500))
                            exportRequest = .conflictedPendingUpload(reference)
                        }
                    }
                    .accessibilityIdentifier("pending-merge-failure.export")
                }

                Button("Discard Pending Upload…", role: .destructive) {
                    viewModel.acknowledgePendingUploadMergeNotice()
                    Task { @MainActor in
                        try? await Task.sleep(for: .milliseconds(500))
                        isConfirmingDiscard = true
                    }
                }
                .accessibilityIdentifier("pending-merge-failure.discard")

                Button("OK", role: .cancel) {
                    viewModel.acknowledgePendingUploadMergeNotice()
                }
                .accessibilityIdentifier("pending-merge-failure.ok")
            } message: {
                Text(blocked?.message ?? "")
            }
            .alert("Discard Pending Upload?", isPresented: $isConfirmingDiscard) {
                Button("Discard Upload", role: .destructive) {
                    Task {
                        await viewModel.discardConflictedPendingUploads()
                    }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("The change saved through AutoFill will no longer be saved to this database. NextPass keeps a timestamped backup on this device before discarding it.")
            }
            .databaseExporter(request: $exportRequest)
    }

    private var mergedMessage: String? {
        guard case .merged(let message, let entries) = viewModel.pendingUploadMergeNotice else { return nil }
        let lines = PendingUploadMergedEntry.summaryLines(for: entries, limit: Self.listedEntryLimit)
        guard lines.isEmpty == false else { return message }
        return message + "\n\n" + lines.joined(separator: "\n")
    }

    private static let listedEntryLimit = 10

    private var blocked: (message: String, canExport: Bool)? {
        if case .blocked(let message, let canExport) = viewModel.pendingUploadMergeNotice {
            return (message, canExport)
        }
        return nil
    }

    private var isClearOfSaveConflictAlerts: Bool {
        viewModel.saveConflict == nil
            && viewModel.mergeSummaryMessage == nil
            && viewModel.mergeFailure == nil
    }
}

extension View {
    func pendingUploadMergeAlert(viewModel: DatabaseViewModel) -> some View {
        modifier(PendingUploadMergeAlertModifier(viewModel: viewModel))
    }
}

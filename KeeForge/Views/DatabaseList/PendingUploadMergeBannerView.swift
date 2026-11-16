import SwiftUI

/// Announces a pending AutoFill upload merged while the database was already
/// open, without interrupting the user. Dismisses itself after a few seconds.
struct PendingUploadMergeBannerView: View {
    let banner: PendingUploadMergeBanner
    let onDismiss: () -> Void

    private static let visibleEntryLimit = 3

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "arrow.triangle.merge")
                .foregroundStyle(Color.accentColor)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text("AutoFill Change Merged")
                    .font(.caption.weight(.semibold))
                if banner.entries.isEmpty {
                    Text("A change saved through AutoFill was merged into this database.")
                        .font(.caption)
                } else {
                    ForEach(
                        PendingUploadMergedEntry.summaryLines(for: banner.entries, limit: Self.visibleEntryLimit),
                        id: \.self
                    ) { line in
                        Text(line)
                            .font(.caption)
                            .lineLimit(2)
                    }
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("pending-merge-banner.message")

            Spacer(minLength: 8)

            Button(action: onDismiss) {
                Image(systemName: "xmark")
                    .font(.caption.weight(.semibold))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Dismiss")
            .accessibilityIdentifier("pending-merge-banner.dismiss")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(Color.accentColor.opacity(0.12))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("pending-merge-banner")
        .task(id: banner.id) {
            try? await Task.sleep(for: .seconds(8))
            guard Task.isCancelled == false else { return }
            onDismiss()
        }
    }
}

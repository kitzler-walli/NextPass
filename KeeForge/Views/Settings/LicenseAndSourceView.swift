import SwiftUI

/// GPL-3.0 notices required for distributing NextPass, a modified version of
/// KeeForge: origin and authors, the full license text, the absence of any
/// warranty, and where the corresponding source code is published.
/// Legal text stays in English in every locale (`verbatim`), like the license itself.
enum ProjectNotice {
    static let sourceURL = URL(string: "https://github.com/kitzler-walli/NextPass")!
    static let upstreamURL = URL(string: "https://github.com/KeeForge/KeeForge")!

    static let summary = """
        NextPass is a modified version of KeeForge, © crazytan (Jia Tan), miquno, ftorga and contributors. \
        Changes © 2026 Stephan Kitzler-Walli.

        NextPass is free software, licensed under the GNU General Public License version 3. \
        It is provided without any warranty, to the extent permitted by law; see the license for details. \
        The complete source code of every released version is available at \
        github.com/kitzler-walli/NextPass.

        App icon: Created with Grok.
        """

    /// The GPL-3.0 text bundled with the app (the repository's LICENSE file).
    static var licenseText: String {
        guard let url = Bundle.main.url(forResource: "LICENSE", withExtension: nil),
              let text = try? String(contentsOf: url, encoding: .utf8) else {
            return "GNU General Public License version 3: https://www.gnu.org/licenses/gpl-3.0.html"
        }
        return text
    }
}

struct LicenseAndSourceView: View {
    var body: some View {
        List {
            Section {
                Text(verbatim: ProjectNotice.summary)
                    .font(.callout)
                Link(destination: ProjectNotice.sourceURL) {
                    Label("Source Code", systemImage: "chevron.left.forwardslash.chevron.right")
                }
                Link(destination: ProjectNotice.upstreamURL) {
                    Label("KeeForge (Original Project)", systemImage: "arrow.triangle.branch")
                }
            }

            Section {
                Text(verbatim: ProjectNotice.licenseText)
                    .font(.caption)
                    .monospaced()
                    .textSelection(.enabled)
            } header: {
                Text(verbatim: "GNU General Public License v3.0")
            }
        }
        .navigationTitle("License")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
    }
}

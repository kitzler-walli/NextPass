import Foundation

enum WebsiteLink {
    /// The URL a stored website value opens: an `http` or `https` URL, or a
    /// bare address such as `example.com`, opened as `https`. Anything else
    /// (`file:`, `javascript:`, another app's scheme) is text to copy.
    static func openableURL(_ value: String) -> URL? {
        let text = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.isEmpty == false, text.contains(where: \.isWhitespace) == false else { return nil }

        let candidate: String
        if let separator = text.range(of: "://") {
            let scheme = text[..<separator.lowerBound].lowercased()
            guard scheme == "http" || scheme == "https" else { return nil }
            candidate = text
        } else {
            // A colon in the authority is only ever a port.
            let authority = text.prefix { "/?#".contains($0) == false }
            if let colon = authority.lastIndex(of: ":") {
                let port = authority[authority.index(after: colon)...]
                guard port.isEmpty == false, port.allSatisfy({ $0.isASCII && $0.isNumber }) else { return nil }
            }
            candidate = "https://" + text
        }

        guard let url = URL(string: candidate), url.host?.isEmpty == false else { return nil }
        return url
    }
}

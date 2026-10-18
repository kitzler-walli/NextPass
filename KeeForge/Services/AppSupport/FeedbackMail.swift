import Foundation

enum FeedbackMail {
    static let address = "feedback@app4that.at"

    static var generalURL: URL? {
        url(subject: String(localized: "NextPass Feedback"), body: "")
    }

    static func url(for failure: DatabaseOpenFailure) -> URL? {
        url(
            subject: String(localized: "NextPass Feedback"),
            body: String(localized: "NextPass couldn't open my database.") + "\n\n\n" + failure.copyableDetails
        )
    }

    static func url(subject: String, body: String) -> URL? {
        var components = URLComponents()
        components.scheme = "mailto"
        components.path = address
        // URLComponents leaves `&`, `=`, and `+` unescaped inside query values,
        // which mail clients would read as separators or spaces.
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~"))
        components.percentEncodedQuery = [("subject", subject), ("body", body)]
            .filter { $0.1.isEmpty == false }
            .map { "\($0.0)=\($0.1.addingPercentEncoding(withAllowedCharacters: allowed) ?? "")" }
            .joined(separator: "&")
        return components.url
    }
}

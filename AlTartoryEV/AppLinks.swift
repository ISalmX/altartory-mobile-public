import Foundation

enum AppLinks {
    static let host = "manage.altartoryev.com"
    static let home = URL(string: "https://manage.altartoryev.com/")!
    static let queue = URL(string: "https://manage.altartoryev.com/queue-screen")!

    static func isInternal(_ url: URL) -> Bool {
        url.scheme?.lowercased() == "https" && url.host?.lowercased() == host
            && (url.port == nil || url.port == 443) && url.user == nil && url.password == nil
    }

    static func isExternalLink(_ url: URL) -> Bool {
        guard url.user == nil, url.password == nil else { return false }
        return ["https", "tel", "mailto"].contains(url.scheme?.lowercased() ?? "")
    }

    static func isTrustedDownload(_ url: URL) -> Bool {
        if isInternal(url) { return true }
        guard url.scheme?.lowercased() == "blob",
              let originURL = URL(string: String(url.absoluteString.dropFirst(5))) else { return false }
        return isInternal(originURL)
    }

    // Scanning selects an outlet only. Server checks its registration and permissions.
    static func isStationCode(_ raw: String) -> Bool {
        let code = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !code.isEmpty, code.count <= 200 else { return false }
        if let url = URL(string: code), isInternal(url) {
            guard url.path.isEmpty || url.path == "/", url.query == nil,
                  let fragment = url.fragment, fragment.hasPrefix("charge=") else { return false }
            return UUID(uuidString: String(fragment.dropFirst(7))) != nil
        }
        return code.range(of: "^[A-Za-z0-9_-]{1,60}$", options: .regularExpression) != nil
    }
}

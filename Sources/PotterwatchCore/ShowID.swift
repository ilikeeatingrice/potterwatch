import CryptoKit
import Foundation

public enum ShowID {
    /// Lower-case scheme and host, no fragment, no trailing slash. Nil unless http or https.
    public static func normalize(_ feedUrl: String) -> String? {
        let trimmed = feedUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        guard var components = URLComponents(string: trimmed),
              let scheme = components.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = components.host?.lowercased(),
              !host.isEmpty
        else { return nil }
        components.scheme = scheme
        components.host = host
        components.fragment = nil
        guard var text = components.string else { return nil }
        while text.hasSuffix("/") { text.removeLast() }
        return text
    }

    /// The first 12 hex characters of the SHA-256 of the normalised address.
    public static func make(feedUrl: String) -> String? {
        guard let normalized = normalize(feedUrl) else { return nil }
        let digest = SHA256.hash(data: Data(normalized.utf8))
        let hex = digest.map { String(format: "%02x", $0) }.joined()
        return String(hex.prefix(12))
    }

    /// True for exactly 12 characters from 0-9 and a-f. Guards file names built from an id.
    public static func isValid(_ id: String) -> Bool {
        id.count == 12 && id.allSatisfy { "0123456789abcdef".contains($0) }
    }
}

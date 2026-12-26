import Foundation

/// An external URL can only offer a code. No automatic join, sign-in or navigation to content.
public enum InviteInput {
    public static let prefix = "https://twogether.example.test/invite#"

    public static func link(_ raw: String) -> String? {
        guard raw.hasPrefix(prefix), raw.utf8.count == prefix.utf8.count + 10 else { return nil }
        return exact(String(raw.dropFirst(prefix.count)))
    }

    public static func manual(_ raw: String) -> String? {
        guard raw.utf8.count <= 96 else { return nil }
        if let value = link(raw) { return value }
        return exact(raw.filter { !" -\t\r\n".contains($0) })
    }

    private static func exact(_ raw: String) -> String? {
        guard raw.utf8.count == 10, raw.utf8.allSatisfy({
            (48...57).contains($0) || (65...70).contains($0) || (97...102).contains($0)
        }) else { return nil }
        return raw.uppercased()
    }
}

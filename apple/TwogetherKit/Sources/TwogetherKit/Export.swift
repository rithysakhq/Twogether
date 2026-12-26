import Foundation

/// Re-encode an allowlist. Never hand an unvalidated server object to a file picker.
public struct PersonalExport: Codable, Equatable, Sendable {
    public struct Entry: Codable, Equatable, Sendable {
        public let day: String
        public let question: String
        public let text: String
        public let voice: Bool
    }
    public let version: Int
    public let name: String
    public let zone: String
    public let entries: [Entry]

    public static func checked(_ data: Data) throws -> Data {
        let file = try JSONDecoder().decode(PersonalExport.self, from: data)
        guard file.version == 1 else { throw ServiceError.invalid }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(file)
    }
}

public extension Letters {
    func personalExport(as session: Session) async throws -> Data {
        let response = try await post(Envelope(.export, ["confirm": session.user.id]), as: session)
        return try PersonalExport.checked(response)
    }
}

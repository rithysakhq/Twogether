import Foundation

/// Only a person's own pending recording may be saved as a draft.
/// Playback data stays in memory and is fetched again for each play.
public struct VoiceDraft: Equatable, Sendable, Codable, CustomStringConvertible {
    public static let maximumSeconds = 45
    public static let maximumBytes = 524_288
    public let bytes: Data
    public let seconds: Int
    public var description: String { "VoiceDraft(redacted)" }

    public init(bytes: Data, seconds: Int) throws {
        guard (1...Self.maximumSeconds).contains(seconds), Self.hasContainer(bytes) else {
            throw ServiceError("audio_invalid")
        }
        self.bytes = bytes
        self.seconds = seconds
    }

    private enum CodingKeys: CodingKey { case bytes, seconds }
    public init(from decoder: Decoder) throws {
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(bytes: fields.decode(Data.self, forKey: .bytes), seconds: fields.decode(Int.self, forKey: .seconds))
    }

    public static func hasContainer(_ bytes: Data) -> Bool {
        (16...maximumBytes).contains(bytes.count) && bytes.dropFirst(4).prefix(4).elementsEqual("ftyp".utf8)
    }
}

private struct AudioReceipt: Decodable { let audio: Data }

public extension Letters {
    func audio(pair: String, day: Day, mine: Bool, as session: Session) async throws -> Data {
        guard day.unlocked, (mine ? day.mine : day.theirs)?.voice == true else { throw ServiceError("locked") }
        let request = Envelope(.audio, ["pair": pair, "day": day.id, "speaker": mine ? "mine" : "theirs"])
        let body = try await post(request, as: session)
        let data = try JSONDecoder().decode(AudioReceipt.self, from: body).audio
        guard VoiceDraft.hasContainer(data) else { throw ServiceError("audio_invalid") }
        return data
    }
}

import Foundation

public struct SundayLetter: Decodable, Sendable, Equatable {
    public let author: String
    public let pairId: String
    public let ending: String
    public let entries: [PersonalExport.Entry]

    public func validated(author id: String, pair: String) throws -> Self {
        guard id == author, pairId == pair, CivilDate.isSunday(ending), entries.count <= 7 else {
            throw ServiceError.invalid
        }
        var last = ""
        for item in entries {
            guard item.day > last, let days = CivilDate.distance(from: item.day, to: ending),
                  (0...6).contains(days), !item.question.isEmpty, item.voice || !item.text.isEmpty
            else { throw ServiceError.invalid }
            last = item.day
        }
        return self
    }

    public func compose(from me: String, to partner: String) -> String {
        guard !entries.isEmpty else { return "" }
        let notes = entries.map { item in
            "“\(item.question)”\n" + (item.text.isEmpty ? "I left this answer in a voice note." : item.text)
        }
        return (["Dear \(partner),", "Here’s what I want to remember from our week."] + notes +
                ["Until our next hello,\n\(me)"]).joined(separator: "\n\n")
    }

    public var key: SundayKey {
        SundayKey(author: author, pairId: pairId, ending: ending, days: entries.map(\.day))
    }
}

public struct SundayKey: Codable, Sendable, Equatable {
    public let author: String
    public let pairId: String
    public let ending: String
    public let days: [String]
}

public struct SundayDraft: Codable, Equatable, Sendable {
    public let key: SundayKey
    public let text: String
    public init(_ letter: SundayLetter, text: String) {
        key = letter.key
        self.text = text
    }
}

public extension Letters {
    func sunday(pair: String, week: String, as session: Session) async throws -> SundayLetter {
        let data = try await post(Envelope(.history, ["pair": pair, "sunday": week]), as: session)
        return try JSONDecoder().decode(SundayLetter.self, from: data)
            .validated(author: session.user.id, pair: pair)
    }
}

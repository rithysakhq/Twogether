import Foundation

/// A civil date is a label in the couple's calendar, never device-local midnight.
public enum CivilDate {
    private static var calendar: Calendar {
        var value = Calendar(identifier: .gregorian)
        value.timeZone = .gmt
        return value
    }

    public static func parse(_ label: String) -> Date? {
        guard label.utf8.count == 10,
              let date = ISO8601DateFormatter().date(from: label + "T12:00:00Z"),
              string(date) == label else { return nil }
        return date
    }

    public static func string(_ date: Date) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    public static func distance(from: String, to: String) -> Int? {
        guard let a = parse(from), let b = parse(to) else { return nil }
        return calendar.dateComponents([.day], from: a, to: b).day
    }

    public static func display(_ label: String) -> String {
        guard let date = parse(label) else { return label }
        return date.formatted(Date.FormatStyle(timeZone: .gmt).year().month(.wide).day())
    }

    static func isSunday(_ label: String) -> Bool {
        guard let date = parse(label) else { return false }
        return calendar.component(.weekday, from: date) == 1
    }
}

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

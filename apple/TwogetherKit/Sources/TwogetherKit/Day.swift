import Foundation

public struct Day: Codable, Identifiable, Equatable, Sendable {
    public let id: String
    public let prompt: String
    public let question: String
    public let reset: String
    public let state: Phase
    public let mine: Reply?
    public let theirs: Reply?
    public let favourite: Bool
    public let skipRequested: Bool
    public let partnerSkip: Bool

    public enum Phase: String, Codable, Sendable {
        case open, waiting, revealed, skipped
    }
    public struct Reply: Codable, Equatable, Sendable {
        public let text: String
        public let voice: Bool
        public let reaction: String?
    }

    public var unlocked: Bool { state == .revealed && mine != nil && theirs != nil }
    /// The server sends a civil day in the couple's time zone. Formatting
    /// a reset instant in a device-local SwiftUI environment can change it.
    public func dateLabel(history: Bool = false, locale: Locale = .autoupdatingCurrent) -> String {
        guard let date = CivilDate.parse(id) else { return id }
        let format = Date.FormatStyle(locale: locale, timeZone: .gmt).day().month(.wide)
        return date.formatted(history ? format.year() : format.weekday(.wide))
    }

    public var resetTime: Date? {
        try? Date(reset, strategy: .iso8601)
    }
}

/// A civil date is a label in the couple's calendar, never device-local midnight.
public enum CivilDate {
    private static let calendar: Calendar = {
        var value = Calendar(identifier: .gregorian)
        value.timeZone = .gmt
        return value
    }()

    public static func parse(_ label: String) -> Date? {
        guard label.utf8.count == 10,
              let date = try? Date(label + "T12:00:00Z", strategy: .iso8601),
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

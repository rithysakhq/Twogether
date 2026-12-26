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
        guard let date = ISO8601DateFormatter().date(from: id + "T12:00:00Z") else { return id }
        let format = Date.FormatStyle(locale: locale, timeZone: .gmt).day().month(.wide)
        return date.formatted(history ? format.year() : format.weekday(.wide))
    }

    public var resetTime: Date? {
        ISO8601DateFormatter().date(from: reset)
    }
}

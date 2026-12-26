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
    public var resetTime: Date? {
        ISO8601DateFormatter().date(from: reset)
    }
}

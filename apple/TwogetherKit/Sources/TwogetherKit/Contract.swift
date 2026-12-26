import Foundation

public struct Identity: Codable, Equatable, Sendable {
    public let id: String
    public let name: String
    public let zone: String
    public let language: String?
}

public struct Pair: Codable, Equatable, Sendable {
    public let id: String
    public let partner: String
    public let zone: String
    public let since: String
    public let streak: Int
    public let visit: String?
}

public struct Invitation: Codable, Equatable, Sendable {
    public let code: String
    public let expires: String
    public let id: String?

    public var valid: Bool {
        guard let expiry = ISO8601DateFormatter().date(from: expires) else { return false }
        return expiry > Date()
    }
}

public struct Snapshot: Codable, Equatable, Sendable {
    public let me: Identity
    public let pair: Pair?
    public let today: Day?
    public let invite: Invitation?
    public let invitationId: String?

    public func validated(for session: Session) throws -> Self {
        guard me.id == session.user.id, (pair == nil) == (today == nil) else { throw ServiceError.invalid }
        if let day = today, !day.consistent { throw ServiceError.invalid }
        if let visit = pair?.visit, CivilDate.parse(visit) == nil { throw ServiceError.invalid }
        return self
    }
}

public struct Page: Codable, Equatable, Sendable {
    public let pairId: String
    public let memories: [Day]
    public let next: String?
}

public struct Session: Codable, Equatable, Sendable {
    public struct User: Codable, Equatable, Sendable { public let id: String }
    public let accessToken: String
    public let user: User
    enum CodingKeys: String, CodingKey {
        case accessToken = "access_token", user
    }
}

public enum Operation: String, Sendable, Codable {
    case state, profile, invite, cancelInvite, join, answer, skip, history
    case react, favourite, unpair, delete, export, audio, language, visit, reminder
}

public struct Envelope: Encodable, Sendable {
    public let op: Operation
    public let arg: [String: String]

    public init(_ op: Operation, _ arg: [String: String] = [:]) {
        self.op = op
        self.arg = arg
    }
}

public struct ServiceError: LocalizedError, Sendable, Equatable {
    public let code: String
    public init(_ code: String) { self.code = code }
    public static let invalid = ServiceError("invalid")
    public static let offline = ServiceError("offline")
    public var errorDescription: String? {
        switch code {
        case "signed_out": "Please sign in again. Your session has ended."
        case "local_email": "Use a local address ending in @example.test."
        case "invalid_code": "That code didn’t work. Try again or request a new one."
        case "name_required": "Enter a first name of up to 48 characters."
        case "slow_down": "Take a little break. Try again in 15 minutes."
        case "self": "That’s your own code. Enter your partner’s instead."
        case "invite_changed": "Your invitation changed on another device. Check the latest one before trying again."
        case "reminder_time": "Choose another time before the next question and two different quiet times."
        case "quiet_hours": "That time is inside your quiet hours. Choose a different time."
        case "reminder_closed": "This question is no longer open for reminders."
        case "reminder_denied": "Notifications are off. You can allow them in Settings whenever you like."
        case "reminder_failed": "We couldn’t set a reminder on this device. Please try again."
        case "expired": "That invitation is no longer available. Ask for a fresh code."
        case "already_paired": "One of you is already paired. No connections were changed."
        case "pair_changed": "Your connection changed. Refresh to see who you’re paired with."
        case "day_changed": "A new day has started. Yesterday’s draft wasn’t sent."
        case "already_sent": "An answer was already sent from another device."
        case "skip_closed": "You can skip only before either of you answers."
        case "skipped": "You both chose to skip today."
        case "length": "Write between 1 and 1,500 characters, or add a voice note."
        case "visit_changed": "The date changed on another device. Check the new plan and try again."
        case "visit_date": "Choose today or a future date in your shared time zone."
        case "timezone": "Choose a time zone from the list."
        case "locked": "This opens after both of you have answered."
        case "audio_invalid": "That recording couldn’t be read. Try a shorter note."
        case "secure_storage": "Private storage is unavailable. Your changes haven’t been saved."
        case "offline": "Can’t reach the local service. Check the connection and try again."
        case "preview": "Only the example is available in this build."
        default: "We couldn’t complete that. Please try again."
        }
    }
}

public struct DraftKey: Codable, Equatable, Sendable {
    public let person: String
    public let pair: String
    public let day: String
    public let prompt: String
    public init?(_ state: Snapshot?) {
        guard let state, let pair = state.pair, let day = state.today else { return nil }
        self.person = state.me.id
        self.pair = pair.id
        self.day = day.id
        self.prompt = day.prompt
    }

    public var arguments: [String: String] { ["pair": pair, "day": day, "prompt": prompt] }
}

public struct PrivateDraft: Codable, Equatable, Sendable {
    public let key: DraftKey
    public var text: String
    public var pending: Bool
    public var voice: VoiceDraft?
    public init(key: DraftKey, text: String, pending: Bool, voice: VoiceDraft? = nil) {
        self.voice = voice
        self.key = key
        self.text = text
        self.pending = pending
    }
}

public extension Day {
    var consistent: Bool {
        switch state {
        case .open, .skipped: mine == nil && theirs == nil && !favourite
        case .waiting: mine != nil && theirs == nil && !favourite
        case .revealed: unlocked
        }
    }
}

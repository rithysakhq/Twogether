import Foundation

public struct ReminderChoice: Sendable {
    public let zone: String
    public let minute: Int
    public let quietFrom: Int
    public let quietUntil: Int
    public init(zone: String, minute: Int, quietFrom: Int, quietUntil: Int) {
        self.zone = zone
        self.minute = minute
        self.quietFrom = quietFrom
        self.quietUntil = quietUntil
    }

    func arguments(for key: DraftKey) -> [String: String] {
        var values = key.arguments
        values["zone"] = zone
        values["minute"] = String(minute)
        values["quietFrom"] = String(quietFrom)
        values["quietUntil"] = String(quietUntil)
        return values
    }
}

public struct ReminderWindow: Codable, Equatable, Sendable {
    public let pairId: String
    public let day: String
    public let prompt: String
    public let reset: String
    public let zone: String
    public let fireAt: String
    public let validUntil: String

    public var fire: Date? { ISO8601DateFormatter().date(from: fireAt) }

    public func current(for state: Snapshot?, in zone: String, now: Date) -> Bool {
        guard let state, let today = state.today, today.state == .open,
              state.pair?.id == pairId, today.id == day, today.prompt == prompt,
              today.reset == reset, zone == self.zone, let fire,
              let stop = ISO8601DateFormatter().date(from: validUntil),
              let boundary = today.resetTime else { return false }
        return fire < stop && stop <= boundary && stop.timeIntervalSince(fire) <= 3600 && now < stop
    }
}

/// Only the opaque request ID goes to the OS. The binding stays in Keychain.
public struct ReminderTicket: Codable, Equatable, Sendable {
    public let id: String
    public let person: String
    public let window: ReminderWindow

    public init(person: String, window: ReminderWindow) {
        id = UUID().uuidString
        self.person = person
        self.window = window
    }

    public func accepts(_ identifier: String, state: Snapshot?, zone: String, now: Date) -> Bool {
        identifier == id && person == state?.me.id &&
        window.current(for: state, in: zone, now: now) && (window.fire.map { $0 <= now } ?? false)
    }
}

public extension Letters {
    func reminder(_ choice: ReminderChoice, for state: Snapshot, as session: Session) async throws -> ReminderTicket {
        guard let key = DraftKey(state), key.person == session.user.id, state.today?.state == .open else {
            throw ServiceError("reminder_closed")
        }
        let result = try await post(Envelope(.reminder, choice.arguments(for: key)), as: session)
        let window = try JSONDecoder().decode(ReminderWindow.self, from: result)
        let now = Date()
        guard window.current(for: state, in: choice.zone, now: now),
              let fire = window.fire, now < fire else { throw ServiceError("reminder_closed") }
        return ReminderTicket(person: key.person, window: window)
    }
}

import Foundation
import Testing
@testable import TwogetherKit

@Test func personalReminderStaysInsideItsWindow() throws {
    struct Input: Decodable {
        let version: Int
        let state: Snapshot
        let window: ReminderWindow
        let cases: [Case]
        struct Case: Decodable { let now: String; let valid: Bool }
    }
    let root = (0..<5).reduce(URL(filePath: #filePath)) { url, _ in url.deletingLastPathComponent() }
    let bytes = try Data(contentsOf: root.appending(path: "shared/reminder-v1.json"))
    let input = try JSONDecoder().decode(Input.self, from: bytes)
    #expect(input.version == 1)
    let ticket = ReminderTicket(person: input.state.me.id, window: input.window)
    let other = ReminderTicket(person: "other", window: input.window)
    let zone = input.window.zone
    for item in input.cases {
        let now = try #require(ISO8601DateFormatter().date(from: item.now))
        #expect(ticket.accepts(ticket.id, state: input.state, zone: zone, now: now) == item.valid)
        #expect(!ticket.accepts("old", state: input.state, zone: zone, now: now))
        #expect(!ticket.accepts(ticket.id, state: nil, zone: zone, now: now))
        #expect(!ticket.accepts(ticket.id, state: input.state, zone: "UTC", now: now))
        #expect(!other.accepts(other.id, state: input.state, zone: zone, now: now))
    }
}

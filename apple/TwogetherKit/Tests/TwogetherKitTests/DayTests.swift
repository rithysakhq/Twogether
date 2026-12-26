import Foundation
import Testing
@testable import TwogetherKit

@Test func oneAnswerIsNeverAReveal() throws {
    let data = Data(#"{"id":"2026-06-01","prompt":"paper-01","question":"What made you stop and smile?","reset":"2026-06-01T14:00:00Z","state":"waiting","mine":{"text":"The dog at the gate.","voice":false},"favourite":false,"skipRequested":false,"partnerSkip":false}"#.utf8)
    let day = try JSONDecoder().decode(Day.self, from: data)
    #expect(!day.unlocked)
    #expect(day.theirs == nil)
    #expect(day.resetTime != nil)
}

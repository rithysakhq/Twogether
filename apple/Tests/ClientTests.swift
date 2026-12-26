import Foundation
import Testing
import TwogetherKit

@Test func aWaitingNoteCannotUnlockTheOtherSide() throws {
    let data = Data(#"{"id":"2026-07-15","prompt":"paper-11","question":"What would we make for breakfast?","reset":"2026-07-16T00:00:00Z","state":"waiting","mine":{"text":"Marmalade on toast","voice":false},"favourite":false,"skipRequested":false,"partnerSkip":false}"#.utf8)
    let day = try JSONDecoder().decode(Day.self, from: data)
    #expect(day.consistent)
    #expect(!day.unlocked)
    #expect(day.theirs == nil)
    #expect(day.resetTime != nil)
}

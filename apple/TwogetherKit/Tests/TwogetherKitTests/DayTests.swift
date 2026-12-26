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

@Test func coupleDateDoesNotFollowViewerTimeZone() throws {
    let json = #"{"id":"2026-12-26","prompt":"paper-23","question":"Tea?","reset":"2026-12-27T00:00:00Z","state":"open","favourite":false,"skipRequested":false,"partnerSkip":false}"#
    let day = try JSONDecoder().decode(Day.self, from: Data(json.utf8))
    let locale = Locale(identifier: "en_AU")
    #expect(day.dateLabel(locale: locale).contains("Saturday"))
    #expect(day.dateLabel(history: true, locale: locale).contains("26 December 2026"))
    var brisbane = Calendar(identifier: .gregorian)
    brisbane.timeZone = try #require(TimeZone(identifier: "Australia/Brisbane"))
    let reset = try #require(day.resetTime)
    #expect(brisbane.component(.day, from: reset) == 27)
    #expect(brisbane.component(.hour, from: reset) == 10)
}

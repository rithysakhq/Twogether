import Foundation
import Testing
@testable import TwogetherKit

@Test func weeklyLetterIsOrderedAndPrivate() throws {
    struct Vector: Decodable {
        let version: Int
        let page: SundayLetter
        let draft: String
    }
    let root = (0..<5).reduce(URL(filePath: #filePath)) { url, _ in url.deletingLastPathComponent() }
    let data = try Data(contentsOf: root.appending(path: "shared/sunday-v1.json"))
    let vector = try JSONDecoder().decode(Vector.self, from: data)
    #expect(vector.version == 1)
    let value = try vector.page.validated(author: "writer", pair: "first-pair")
    #expect(value.compose(from: "Fern", to: "Mika") == vector.draft)
    #expect(value.key.days == ["2030-04-01", "2030-04-07"])
    #expect(throws: ServiceError.self) { try value.validated(author: "visitor", pair: "first-pair") }
    #expect(throws: ServiceError.self) { try value.validated(author: "writer", pair: "new") }
    for ending in ["2030-04-07", "2030-04-14", "not-a-day", "2030-04-08"] {
        let bad = SundayLetter(author: value.author, pairId: value.pairId, ending: ending,
                               entries: ending == value.ending ? value.entries.reversed() : value.entries)
        #expect(throws: ServiceError.self) { try bad.validated(author: value.author, pair: value.pairId) }
    }
    #expect(CivilDate.distance(from: "2026-03-07", to: "2026-03-09") == 2)
    #expect(CivilDate.parse("2027-02-29") == nil)
}

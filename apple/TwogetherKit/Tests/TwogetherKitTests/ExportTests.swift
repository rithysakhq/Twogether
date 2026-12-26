import Foundation
import Testing
@testable import TwogetherKit

@Test func personalExportDropsUnrecognisedFields() throws {
    let input = Data("""
    {"version":1,"name":"Fern","zone":"UTC","session":"omit",
     "entries":[{"day":"2026-03-07","question":"What did you see?",
                 "text":"A garden","voice":false,"theirs":"omit"}]}
    """.utf8)
    let checked = try PersonalExport.checked(input)
    let decoded = try JSONDecoder().decode(PersonalExport.self, from: checked)
    #expect(decoded.entries.map(\.text) == ["A garden"])
    #expect(!String(decoding: checked, as: UTF8.self).contains("omit"))
    let newer = Data(#"{"version":2,"name":"Fern","zone":"UTC","entries":[]}"#.utf8)
    #expect(throws: ServiceError.self) { try PersonalExport.checked(newer) }
}

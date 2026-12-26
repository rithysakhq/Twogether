import Foundation
import Testing
@testable import TwogetherKit

@Test func externalInvitesHaveOneExactShape() throws {
    struct Cases: Decodable {
        let version: Int
        let cases: [Vector]
        struct Vector: Decodable { let url: String; let code: String? }
    }
    let root = (0..<5).reduce(URL(filePath: #filePath)) { url, _ in url.deletingLastPathComponent() }
    let data = try Data(contentsOf: root.appending(path: "shared/invites-v1.json"))
    let vectors = try JSONDecoder().decode(Cases.self, from: data)
    #expect(vectors.version == 1)
    for item in vectors.cases { #expect(InviteInput.link(item.url) == item.code) }
    #expect(InviteInput.manual(" a10fc-39bb2 ") == "A10FC39BB2")
    #expect(InviteInput.manual("a10fc39bb2?") == nil)
    #expect(InviteInput.manual("１２３４５６７８９０") == nil)
}

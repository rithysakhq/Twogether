import Foundation
import Testing
@testable import TwogetherKit

@Test func sharedRevealVectors() throws {
    struct Vectors: Decodable {
        let version: Int
        let cases: [Vector]
        struct Vector: Decodable {
            let day: Day
            let valid: Bool
            let unlocked: Bool
        }
    }
    let source = URL(filePath: #filePath)
    let root = (0..<5).reduce(source) { url, _ in url.deletingLastPathComponent() }
    let data = try Data(contentsOf: root.appending(path: "shared/contract-v1.json"))
    let vectors = try JSONDecoder().decode(Vectors.self, from: data)
    #expect(vectors.version == 1)
    #expect(vectors.cases.count >= 8)
    for item in vectors.cases {
        #expect(item.day.consistent == item.valid)
        #expect(item.day.unlocked == item.unlocked)
    }
}

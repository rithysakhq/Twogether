import Foundation
import Testing
@testable import TwogetherKit

/// Explicitly opt into a disposable service and the Kotlin companion test.
/// File exchange is limited to a throwaway private test directory.
private let bridgePath = ProcessInfo.processInfo.environment["TW_BRIDGE"]

@Test(.enabled(if: bridgePath != nil && LetterService.enabled))
func localPairAcrossLanguages() async throws {
    let folder = URL(filePath: try #require(bridgePath))
    let api = LetterService()
    let voice = ProcessInfo.processInfo.environment["TW_TEST_VOICE"] == "1"
    let first = voice ? try SyntheticTone.encode(in: folder, frequency: 330) : nil
    let second = voice ? try SyntheticTone.encode(in: folder, frequency: 510) : nil
    try first?.write(to: folder.appending(path: "north.m4a"))
    try second?.write(to: folder.appending(path: "south.m4a"))
    let email = "fern@example.test"
    func write(_ marker: String, _ value: String = "ready") throws {
        try Data(value.utf8).write(to: folder.appending(path: marker), options: .atomic)
    }
    func waitFor(_ marker: String) async throws {
        for _ in 0..<900 {
            if FileManager.default.fileExists(atPath: folder.appending(path: marker).path) { return }
            try await Task.sleep(for: .milliseconds(100))
        }
        throw ServiceError("peer_timeout")
    }

    try await api.requestCode(email)
    struct Mail: Decodable { let token: String }
    let mail = try JSONDecoder().decode(Mail.self, from: Data(contentsOf: folder.appending(path: email)))
    let me = try await api.verify(email, code: mail.token)
    let profile = try await api.snapshot(Envelope(.profile, ["name": "Fern", "zone": "Australia/Brisbane"]), as: me)
    #expect(profile.pair == nil)
    for turn in 1...2 {
        let state = try await api.snapshot(Envelope(.invite), as: me)
        let invitation = try #require(state.invite)
        try write("invite-\(turn)", invitation.code)
        try await waitFor("joined-\(turn)")
        let paired = try await api.snapshot(Envelope(.state), as: me)
        let key = try #require(DraftKey(paired))
        #expect(paired.pair?.partner == "Mika")
        #expect(paired.pair?.zone == "Australia/Brisbane")
        #expect(paired.today?.theirs == nil)
        #expect(paired.today?.mine == nil)
        #expect(try await api.page(key.arguments, as: me).memories.isEmpty)
        var args = key.arguments
        args["text"] = "A warm loaf on the walk home"
        if let first { args["audio"] = first.base64EncodedString() }
        if turn == 1 {
            let sent = try await api.snapshot(Envelope(.answer, args), as: me)
            #expect(sent.today?.state == .waiting)
            #expect(sent.today?.theirs == nil)
            try write("sealed-\(turn)")
            try await waitFor("replied-\(turn)")
        } else {
            try await waitFor("sealed-\(turn)")
            let raw = try await api.post(Envelope(.state), as: me)
            #expect(!String(decoding: raw, as: UTF8.self).contains("rosemary"))
            let locked = try JSONDecoder().decode(Snapshot.self, from: raw)
            #expect(locked.today?.state == .open)
            #expect(locked.today?.theirs == nil)
            #expect(try await api.page(key.arguments, as: me).memories.isEmpty)
            if voice {
                await #expect(throws: ServiceError("locked")) {
                    _ = try await api.post(Envelope(.audio, ["pair": key.pair, "day": key.day, "speaker": "theirs"]), as: me)
                }
            }
            let reply = try await api.snapshot(Envelope(.answer, args), as: me)
            #expect(reply.today?.unlocked == true)
            try write("replied-\(turn)")
        }
        let page = try await api.page(key.arguments, as: me)
        #expect(page.memories.count == 1)
        #expect(page.memories.first?.theirs?.text == "The rosemary by our gate")
        if let first, let second {
            let memory = try #require(page.memories.first)
            let own = try await api.audio(pair: key.pair, day: memory, mine: true, as: me)
            let theirs = try await api.audio(pair: key.pair, day: memory, mine: false, as: me)
            #expect(own == first && theirs == second)
            try SyntheticTone.verify(theirs, in: folder)
        }
        try await waitFor("checked-\(turn)")
        let cleared = try await api.snapshot(Envelope(.unpair, ["pair": key.pair, "confirm": me.user.id]), as: me)
        #expect(cleared.pair == nil)
        try write("ended-\(turn)")
        try await waitFor("denied-\(turn)")
    }
    await api.signOut(me)
}

@Test func networkTransportMatchesBuildConfiguration() async throws {
    #if DEBUG && (targetEnvironment(simulator) || os(macOS))
    #expect(LetterService.enabled)
    #else
    #expect(!LetterService.enabled)
    let api = LetterService()
    let email = "fern@example.test"
    let preview = ServiceError("preview")
    await #expect(throws: preview) { try await api.requestCode(email) }
    await #expect(throws: preview) { _ = try await api.verify(email, code: "") }
    let session = Session(accessToken: "", user: .init(id: ""))
    await #expect(throws: preview) { _ = try await api.post(Envelope(.state), as: session) }
    #endif
}

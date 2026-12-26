import AVFAudio
import Foundation
import Testing
@testable import TwogetherKit

@Test func syntheticAACRoundTrip() throws {
    let directory = FileManager.default.temporaryDirectory
    let data = try SyntheticTone.encode(in: directory, frequency: 320)
    let draft = try VoiceDraft(bytes: data, seconds: 1)
    try SyntheticTone.verify(draft.bytes, in: directory)
    #expect(throws: ServiceError("audio_invalid")) { try VoiceDraft(bytes: data, seconds: 46) }
    #expect(throws: ServiceError("audio_invalid")) { try VoiceDraft(bytes: Data(count: 28), seconds: 1) }
    #expect(throws: ServiceError("audio_invalid")) { try VoiceDraft(bytes: Data(count: 524_289), seconds: 1) }
}

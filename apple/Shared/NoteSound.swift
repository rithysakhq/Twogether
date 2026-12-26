import AVFoundation
import Foundation
import Observation
import TwogetherKit

/// Only a user action starts input or output. Playback never uses a URL.
/// A generation invalidates pending authorization, networking and timers
/// when the view disappears or the active person or relationship changes.
@Observable @MainActor
final class NoteSound {
    private var recorder: AVAudioRecorder?
    private var recordingFile: FileHandle?
    private var player: AVAudioPlayer?
    private var watch: Task<Void, Never>?
    private var generation = 0
    private var ownsAudioSession = false
    private(set) var isRecording = false
    private(set) var requesting = false
    private(set) var seconds = 0
    private(set) var playing: String?
    private(set) var loading = false

    func begin(store: LetterStore, key: DraftKey,
               permission: () async -> Bool = { await AVAudioApplication.requestRecordPermission() }) async {
        guard LetterService.enabled, store.draftKey == key, store.snapshot?.today?.state == .open,
              !store.busy, !requesting else { return }
        stop()
        let ticket = generation
        requesting = true
        let allowed = await permission()
        guard ticket == generation else { return }
        requesting = false
        guard allowed else {
            store.message = "Microphone access is off. You can still write a note or enable access in Settings."
            return
        }
        guard store.draftKey == key, store.snapshot?.today?.state == .open, !store.busy else { return }
        let url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString + ".m4a")
        defer { try? FileManager.default.removeItem(at: url) }
        do {
            #if os(iOS)
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.record, mode: .default)
            try session.setActive(true)
            ownsAudioSession = true
            #endif
            let capture = try AVAudioRecorder(url: url, settings: [
                AVFormatIDKey: kAudioFormatMPEG4AAC, AVNumberOfChannelsKey: 1,
                AVSampleRateKey: 44_100, AVEncoderBitRateKey: 64_000
            ])
            recorder = capture
            guard capture.prepareToRecord() else { throw ServiceError("audio_invalid") }
            #if os(iOS)
            try FileManager.default.setAttributes([.protectionKey: FileProtectionType.complete], ofItemAtPath: url.path)
            #endif
            guard capture.record(forDuration: Double(VoiceDraft.maximumSeconds)) else {
                throw ServiceError("audio_invalid")
            }
            // Keep only open file descriptors while recording. The temporary
            // name must disappear even if capture is interrupted.
            recordingFile = try FileHandle(forReadingFrom: url)
            try FileManager.default.removeItem(at: url)
            isRecording = true
            seconds = 0
            watch = Task { [weak self, weak store] in
                while !Task.isCancelled {
                    do { try await Task.sleep(for: .milliseconds(150)) } catch { return }
                    guard let self, let store, self.generation == ticket, let capture = self.recorder else { return }
                    if !capture.isRecording || capture.currentTime >= Double(VoiceDraft.maximumSeconds) {
                        self.finish(store: store, key: key)
                        return
                    }
                    self.seconds = Int(capture.currentTime)
                }
            }
        } catch {
            stop()
            store.message = "Couldn’t start recording. You can try again or write instead."
        }
    }

    func finish(store: LetterStore, key: DraftKey) {
        guard isRecording, let capture = recorder, let file = recordingFile else { return }
        capture.stop()
        do {
            try file.seek(toOffset: 0)
            guard let data = try file.read(upToCount: VoiceDraft.maximumBytes + 1) else {
                throw ServiceError("audio_invalid")
            }
            let duration = try AVAudioPlayer(data: data).duration
            guard duration > 0, duration.isFinite, duration <= Double(VoiceDraft.maximumSeconds + 1) else {
                throw ServiceError("audio_invalid")
            }
            let draft = try VoiceDraft(bytes: data, seconds: min(VoiceDraft.maximumSeconds, Int(ceil(duration))))
            stop()
            store.attach(draft, for: key)
        } catch {
            stop()
            store.message = "Couldn’t save this recording. Try recording again or write a note."
        }
    }

    func play(id: String, store: LetterStore, fetch: () async -> Data?) async {
        guard LetterService.enabled else { return }
        stop()
        let ticket = generation
        playing = id
        loading = true
        let clip = await fetch()
        guard ticket == generation else { return }
        guard let clip, !Task.isCancelled else { stop(); return }
        do {
            let output = try AVAudioPlayer(data: clip)
            guard output.duration > 0, output.duration <= Double(VoiceDraft.maximumSeconds + 1)
            else { throw ServiceError("audio_invalid") }
            #if os(iOS)
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .spokenAudio)
            try session.setActive(true)
            ownsAudioSession = true
            #endif
            player = output
            guard output.play() else { throw ServiceError("audio_invalid") }
            loading = false
            watch = Task { [weak self] in
                while !Task.isCancelled {
                    do { try await Task.sleep(for: .milliseconds(150)) } catch { return }
                    guard let self, self.generation == ticket else { return }
                    if self.player?.isPlaying != true { self.stop(); return }
                }
            }
        } catch {
            stop()
            store.message = "This voice note couldn’t play. Try again in a moment."
        }
    }

    func stop() {
        generation += 1
        watch?.cancel()
        watch = nil
        recorder?.stop()
        recorder = nil
        try? recordingFile?.close()
        recordingFile = nil
        player?.stop()
        player = nil
        seconds = 0
        isRecording = false
        requesting = false
        loading = false
        playing = nil
        #if os(iOS)
        if ownsAudioSession {
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
            ownsAudioSession = false
        }
        #endif
    }
}

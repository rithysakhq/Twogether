import SwiftUI
import TwogetherKit

struct VoiceControls: View {
    @Bindable var store: LetterStore
    let key: DraftKey

    var body: some View {
        let sound = store.sound
        if sound.isRecording {
            VStack(alignment: .leading, spacing: 8) {
                Label("Recording · \(sound.seconds) of 45 seconds", systemImage: "mic.fill")
                    .foregroundStyle(Paper.berry).monospacedDigit()
                ProgressView(value: Double(sound.seconds), total: Double(VoiceDraft.maximumSeconds))
                HStack(spacing: 24) {
                    Button("Stop", systemImage: "stop.circle.fill") { sound.finish(store: store, key: key) }
                        .disabled(sound.seconds < 1).frame(minHeight: 44)
                    Button("Cancel") { sound.stop() }.frame(minHeight: 44)
                }
            }
        } else if let draft = store.recording {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 24) { controls(draft) }
                VStack(alignment: .leading, spacing: 4) { controls(draft) }
            }
            Hint("Only you can hear this preview. Discard it to record again.")
        } else {
            Button {
                Task { await sound.begin(store: store, key: key) }
            } label: {
                Label("Record a voice note · 45 sec", systemImage: "mic")
                    .frame(minHeight: 44).multilineTextAlignment(.leading)
            }
            .buttonStyle(.borderless).disabled(store.busy || sound.requesting)
            .accessibilityIdentifier("record-note")
        }
    }

    @ViewBuilder private func controls(_ draft: VoiceDraft) -> some View {
        PlayVoice(store: store, id: "draft", label: "Preview · \(draft.seconds) sec") { draft.bytes }
        Button("Discard recording", role: .destructive) {
            store.attach(nil, for: key)
        }.disabled(store.busy).frame(minHeight: 44)
    }
}

struct PlayVoice: View {
    @Bindable var store: LetterStore
    let id: String
    let label: String
    let fetch: () async -> Data?

    var body: some View {
        let sound = store.sound
        let active = sound.playing == id
        let title = active ? (sound.loading ? "Cancel loading" : "Stop playback") : label
        Button {
            if active { sound.stop() }
            else { Task { await sound.play(id: id, store: store, fetch: fetch) } }
        } label: {
            Label(title, systemImage: active ? "stop.circle" : "play.circle")
                .frame(minHeight: 44).multilineTextAlignment(.leading)
        }
        .buttonStyle(.borderless)
        .onDisappear { if sound.playing == id { sound.stop() } }
    }
}

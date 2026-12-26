import SwiftUI
import TwogetherKit

struct Today: View {
    @Bindable var store: LetterStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var size
    @FocusState private var writing: Bool
    #if os(iOS)
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    private var compact: Bool { verticalSizeClass == .compact }
    private var pinSend: Bool { writing || (horizontalSizeClass == .compact && !compact && !size.isAccessibilitySize) }
    #else
    private let compact = false
    private let pinSend = false
    #endif

    var body: some View {
        PageLayout(spacing: 16, top: 12) {
            if let day = store.snapshot?.today, let pair = store.snapshot?.pair {
                if !writing && !compact {
                    heading(day, pair: pair)
                }
                Text(day.question).font(writing ? .system(.title3, design: .serif, weight: .semibold) : compact ? Paper.title : size.readingQuestion)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                bodyForDay(day, pair: pair)
                if !writing, let reset = day.resetTime {
                    let city = pair.zone.split(separator: "/").last.map(String.init)?.replacingOccurrences(of: "_", with: " ") ?? pair.zone
                    let local = reset.formatted(.dateTime.weekday(.abbreviated).hour().minute())
                    let place = TimeZone.autoupdatingCurrent.identifier == pair.zone
                        ? " · \(city)" : " here · midnight in \(city)"
                    Hint("Next question \(local)\(place)", symbol: "clock")
                }
            }
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.22), value: store.snapshot?.today?.state)
        .refreshable { await store.refresh() }
        #if os(iOS)
        #if DEBUG && targetEnvironment(simulator)
        .onAppear { if store.snapshot?.today?.state == .open { FrameGauge.shared.observed(.ready) } }
        .onChange(of: store.draft.isEmpty) { _, empty in
            if !empty { FrameGauge.shared.observed(.edit) }
        }
        .onChange(of: store.pending || store.busy) { _, submitting in
            if submitting { FrameGauge.shared.observed(.feedback) }
        }
        .onChange(of: store.snapshot?.today?.state) { _, state in
            if state == .revealed {
                FrameGauge.shared.observed(.feedback)
                FrameGauge.shared.observed(.reveal)
            }
        }
        #endif
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if pinSend && store.snapshot?.today?.state == .open && !store.sound.isRecording {
                HStack(spacing: 16) {
                    if writing {
                        Button("Done") { writing = false }
                            .frame(minWidth: 44, minHeight: 44)
                            .accessibilityHint("Close the keyboard and keep your draft")
                        Primary("Send", symbol: "paperplane", busy: store.busy) { send() }
                            .disabled(!store.readyToSend)
                            .keyboardShortcut(.return, modifiers: .command)
                    } else {
                        submission
                    }
                }
                .frame(maxWidth: 620)
                .padding(.horizontal, Paper.gutter).padding(.vertical, writing ? 4 : 8)
                .frame(maxWidth: .infinity)
                .background(Paper.page, ignoresSafeAreaEdges: [])
            }
        }
        #endif
    }

    @ViewBuilder private func heading(_ day: Day, pair: Pair) -> some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 6) {
                Eyebrow(day.unlocked ? "Both notes are open" : "A note for " + pair.partner)
                Text(day.dateLabel()).font(.subheadline).foregroundStyle(Paper.muted)
            }
            Spacer()
            if !size.isAccessibilitySize { NotesMark(size: 56) }
        }
    }

    @ViewBuilder private func bodyForDay(_ day: Day, pair: Pair) -> some View {
        switch day.state {
        case .open: composer(day)
        case .waiting:
            if let mine = day.mine {
                Note(author: "You", bodyText: mine.text, voice: mine.voice)
            }
            Label("Sent and sealed", systemImage: "lock.fill")
                .font(.headline).foregroundStyle(Paper.teal)
            Text("Your notes will open together after \(pair.partner) answers. You can come back later.")
                .foregroundStyle(Paper.muted)
        case .revealed:
            Revealed(day: day, partner: pair.partner, store: store)
                .transition(.opacity)
        case .skipped:
            Hint("You both took today off. Tomorrow brings a new question.", symbol: "leaf")
        }
    }

    private func send() {
        #if os(iOS) && DEBUG && targetEnvironment(simulator)
        FrameGauge.shared.begin(.feedback)
        #endif
        writing = false
        Task { await store.submit() }
    }

    @ViewBuilder
    private func composer(_ day: Day) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            TextField("Write your note…", text: Binding(get: { store.draft }, set: store.edit), prompt: Text("Write your note…").foregroundStyle(Paper.muted), axis: .vertical)
                .lineLimit(3...10).textFieldStyle(.plain).font(size.readingBody)
                .accessibilityLabel("Your answer").accessibilityIdentifier("composer").focused($writing)
                .disabled(store.busy)
            Divider()
            let layout = size.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
                : AnyLayout(HStackLayout(spacing: 12))
            layout {
                Label(store.pending ? "Pending" : store.draft.isEmpty ? "Private until you both answer" : "Private draft",
                      systemImage: store.pending ? "clock" : "lock")
                if !size.isAccessibilitySize { Spacer(minLength: 0) }
                Text("\(store.draft.unicodeScalars.count) / 1,500")
                    .monospacedDigit().foregroundStyle(store.validLength ? Paper.muted : Paper.danger)
            }
            .font(.footnote).foregroundStyle(Paper.muted)
        }.stationery()
        if LetterService.enabled, let key = store.draftKey {
            VoiceControls(store: store, key: key)
                .onChange(of: store.sound.isRecording) { _, active in if active { writing = false } }
        }
        if !pinSend && !store.sound.isRecording { submission }
        if !writing && !store.pending && !store.sound.isRecording { skipControls(day) }
    }

    private var submission: some View {
        Primary(store.pending ? "Retry sending" : "Send my note", symbol: "paperplane", busy: store.busy) {
            send()
        }.disabled(!store.readyToSend)
    }

    @ViewBuilder private func skipControls(_ day: Day) -> some View {
        if day.partnerSkip && !day.skipRequested {
            Hint("Your partner offered a day off. Agree to skip, or send a note to keep today’s question.", symbol: "leaf")
        }
        if day.skipRequested {
            Hint("You offered to skip. The day stays open unless you both agree.", symbol: "leaf")
        }
        QuietButton(day.skipRequested ? "Withdraw skip request" : day.partnerSkip ? "Agree to skip today" : "Suggest skipping today") {
            guard var args = store.draftKey?.arguments else { return }
            args["enabled"] = String(!day.skipRequested)
            Task { await store.perform(.skip, args) }
        }
    }
}

struct Revealed: View {
    @Environment(\.dynamicTypeSize) private var size
    @State private var wide = false
    let day: Day
    let partner: String
    @Bindable var store: LetterStore
    var body: some View {
        if day.unlocked, let mine = day.mine, let theirs = day.theirs {
            let layout = wide && size < .xxLarge
                ? AnyLayout(HStackLayout(alignment: .top, spacing: 16))
                : AnyLayout(VStackLayout(alignment: .leading, spacing: 16))
            layout {
                reply(theirs, mine: false)
                reply(mine, mine: true)
            }
            .frame(maxWidth: .infinity)
            .onGeometryChange(for: Bool.self) { $0.size.width >= 560 } action: { wide = $0 }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 16) { actions }
                VStack(alignment: .leading, spacing: 4) { actions }
            }
        }
    }

    private func reply(_ value: Day.Reply, mine: Bool) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Note(author: mine ? "You" : partner, bodyText: value.text,
                 theirs: !mine, reaction: value.reaction, voice: value.voice && value.text.isEmpty)
            if value.voice && LetterService.enabled {
                PlayVoice(store: store, id: day.id + (mine ? ".mine" : ".theirs"),
                          label: mine ? "Play your voice note" : "Play " + partner + "’s voice note") {
                    await store.listen(day, mine: mine)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private var actions: some View {
        Button {
            Task { await store.perform(.favourite, ["day": day.id, "enabled": String(!day.favourite)]) }
        } label: {
            Label(day.favourite ? "Favourited" : "Favourite", systemImage: day.favourite ? "star.fill" : "star")
                .frame(minHeight: 44)
        }.buttonStyle(.borderless)
        Menu {
            Button("Love this") { react("heart") }
            Button("Made me smile") { react("smile") }
            Button("Let’s talk") { react("talk") }
            if day.theirs?.reaction != nil { Button("Remove reaction") { react("") } }
        } label: {
            Label("React", systemImage: "heart").frame(minHeight: 44)
        }
        .menuStyle(.borderlessButton)
    }

    private func react(_ value: String) {
        Task { await store.perform(.react, ["day": day.id, "reaction": value]) }
    }
}

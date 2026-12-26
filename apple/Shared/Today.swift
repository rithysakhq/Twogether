import SwiftUI
import TwogetherKit

struct Today: View {
    @Bindable var store: LetterStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var writing: Bool
    #if os(iOS)
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    #endif

    private var journal: Bool {
        #if DEBUG
        ProcessInfo.processInfo.arguments.contains("-JournalStyle")
        #else
        false
        #endif
    }

    var body: some View {
        PageLayout(spacing: 16, top: 12) {
            if let day = store.snapshot?.today, let pair = store.snapshot?.pair {
                if !writing {
                    heading(day, pair: pair)
                }
                Text(day.question).font(writing ? Paper.title : journal ? Paper.title : Paper.question)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                bodyForDay(day, pair: pair)
                if !writing, let reset = day.resetTime {
                    Hint("Next question \(reset.formatted(date: .abbreviated, time: .shortened)) here. Midnight in \(pair.zone.split(separator: "/").last.map(String.init)?.replacingOccurrences(of: "_", with: " ") ?? pair.zone).", symbol: "clock")
                }
            }
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.22), value: store.snapshot?.today?.state)
        .refreshable { await store.refresh() }
        #if os(iOS)
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Button("Done") { writing = false }
                Spacer()
                if verticalSizeClass == .compact || dynamicTypeSize.isAccessibilitySize {
                    Button("Send", systemImage: "paperplane") { send() }
                        .disabled(!store.hasText || !store.validLength || store.busy)
                }
            }
        }
        #endif
    }

    @ViewBuilder private func heading(_ day: Day, pair: Pair) -> some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 6) {
                Eyebrow(day.unlocked ? "Both notes are open" : "A note for " + pair.partner)
                if let reset = day.resetTime {
                    Text(reset.addingTimeInterval(-1), format: Date.FormatStyle(timeZone: TimeZone(identifier: pair.zone) ?? .gmt).weekday(.wide).day().month(.wide))
                        .font(.subheadline).foregroundStyle(Paper.muted)
                }
            }
            Spacer()
            if !journal { NotesMark(size: 56) }
        }
        if journal { Divider() }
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
            Revealed(day: day, partner: pair.partner, store: store, journal: journal)
                .transition(.opacity)
        case .skipped:
            Hint("You both took today off. Tomorrow brings a new question.", symbol: "leaf")
        }
    }

    private func send() {
        writing = false
        Task { await store.submit() }
    }

    @ViewBuilder
    private func composer(_ day: Day) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            TextField("Write your note…", text: Binding(get: { store.draft }, set: store.edit), prompt: Text("Write your note…").foregroundStyle(Paper.muted), axis: .vertical)
                .lineLimit(3...10).textFieldStyle(.plain).font(.body)
                .accessibilityLabel("Your answer").accessibilityIdentifier("composer").focused($writing)
                .disabled(store.busy)
            Divider()
            HStack {
                Label(store.pending ? "Pending" : store.draft.isEmpty ? "Private until you both answer" : "Private draft",
                      systemImage: store.pending ? "clock" : "lock")
                Spacer()
                Text("\(store.draft.unicodeScalars.count) / 1,500")
                    .monospacedDigit().foregroundStyle(store.validLength ? Paper.muted : Paper.danger)
            }
            .font(.footnote).foregroundStyle(Paper.muted)
        }.stationery()
        Primary(store.pending ? "Retry sending" : "Send my note", symbol: "paperplane", busy: store.busy) {
            send()
        }.disabled(!store.hasText || !store.validLength)
        if !writing { skipControls(day) }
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
    let day: Day
    let partner: String
    @Bindable var store: LetterStore
    var journal = false
    var body: some View {
        if day.unlocked, let mine = day.mine, let theirs = day.theirs {
            if journal {
                Divider()
                Text(partner).font(.headline).foregroundStyle(Paper.teal)
                Text(verbatim: theirs.text)
                Divider()
                Text("You").font(.headline).foregroundStyle(Paper.berry)
                Text(verbatim: mine.text)
                Divider()
            } else {
                Note(author: partner, bodyText: theirs.text, theirs: true, reaction: theirs.reaction, voice: theirs.voice)
                Note(author: "You", bodyText: mine.text, reaction: mine.reaction, voice: mine.voice)
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 16) { actions }
                VStack(alignment: .leading, spacing: 4) { actions }
            }
        }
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

import SwiftUI
import TwogetherKit

struct Memories: View {
    @Environment(\.dynamicTypeSize) private var size
    @Bindable var store: LetterStore

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 16) {
                Text("Memories").font(Paper.question)
                SundayInvitation(store: store)
                Toggle("Favourites only", isOn: $store.favouritesOnly)
                    .toggleStyle(.switch).frame(minHeight: 44)
                if store.memories.isEmpty && !store.loadingPage {
                    NotesMark(size: 100).padding(.top, 16)
                    Text(store.search.isEmpty && !store.favouritesOnly ? "A home for your notes" : "No matching notes")
                        .font(Paper.title)
                    Text(store.search.isEmpty && !store.favouritesOnly
                         ? "Once you both answer, your first question and both replies will appear here."
                         : "Try a different phrase or turn off the favourites filter.")
                        .foregroundStyle(Paper.muted)
                }
                if let pair = store.snapshot?.pair {
                    ForEach(store.memories) { day in
                        VStack(alignment: .leading, spacing: 16) {
                            Divider()
                            Eyebrow(day.dateLabel(history: true))
                            Text(day.question).font(size >= .xxLarge ? size.readingQuestion : .system(.title2, design: .serif, weight: .semibold))
                            Revealed(day: day, partner: pair.partner, store: store)
                        }
                    }
                }
                if store.loadingPage {
                    ProgressView("Finding your notes…")
                } else if store.next != nil {
                    QuietButton("Earlier notes") { Task { await store.loadHistory(more: true) } }
                }
            }
            .frame(maxWidth: 620, alignment: .leading).padding(Paper.gutter).frame(maxWidth: .infinity)
        }
        .background(Paper.page)
        .foregroundStyle(Paper.ink)
        .searchable(text: $store.search, prompt: "Search questions and notes")
        .task(id: store.search + String(store.favouritesOnly) + (store.snapshot?.me.language ?? "en")) {
            if !store.search.isEmpty {
                do { try await Task.sleep(for: .milliseconds(260)) } catch { return }
            }
            await store.loadHistory()
        }
        .refreshable { await store.loadHistory() }
        #if os(iOS) && DEBUG && targetEnvironment(simulator)
        .onChange(of: store.memories.count) { _, count in
            if count > 0 { FrameGauge.shared.observed(.history) }
        }
        .onScrollPhaseChange { _, next in FrameGauge.shared.scroll(next.isScrolling) }
        .onDisappear { FrameGauge.shared.finish() }
        #endif
    }
}

struct Us: View {
    @Bindable var store: LetterStore
    @AppStorage("appearance") private var appearance = "System"
    @State private var unpair = false

    var body: some View {
        PageLayout(spacing: 16, top: 16) {
            if let state = store.snapshot, let pair = state.pair {
                NotesMark(size: 64)
                Text(state.me.name + " & " + pair.partner).font(Paper.question)
                if let date = ISO8601DateFormatter().date(from: pair.since), let zone = TimeZone(identifier: pair.zone) {
                    let label = date.formatted(Date.FormatStyle(timeZone: zone).day().month(.wide).year())
                    Hint("Paired on \(label)", symbol: "calendar")
                }
                Hint("Your shared day resets at midnight in \(pair.zone).", symbol: "clock")
                if pair.streak > 0 {
                    Hint("\(pair.streak) \(pair.streak == 1 ? "day" : "days") of notes together", symbol: "flame")
                }
                VisitPanel(store: store, state: state, pair: pair)
                Divider()
                if LetterService.enabled { PersonalReminder(store: store) }
                ProfileEditor(store: store)
                Picker("Appearance", selection: $appearance) {
                    ForEach(["System", "Light", "Dark"], id: \.self) { Text($0) }
                }
                .pickerStyle(.segmented)
                ReadingPreference()
                Divider()
                Label("Local demo", systemImage: "desktopcomputer").font(.headline)
                Text("Only synthetic notes belong here. This service forgets them when it shuts down.")
                    .foregroundStyle(Paper.muted)
                QuietButton("Sign out") { Task { await store.signOut() } }
                Button("End this pairing…", role: .destructive) { unpair = true }
                    .accessibilityIdentifier("unpair-start")
                    .frame(minHeight: 44)
                    .confirmationDialog("Unpair from \(pair.partner)?", isPresented: $unpair, titleVisibility: .visible) {
                        Button("Unpair both accounts", role: .destructive) {
                            Task { await store.perform(.unpair, ["confirm": state.me.id]) }
                        }
                    } message: {
                        Text("You’ll both lose access to these notes and favourites. Pairing again starts a new history.")
                    }
                AccountTools(store: store)
            }
        }
    }
}

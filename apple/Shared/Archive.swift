import SwiftUI
import TwogetherKit

struct Memories: View {
    @Bindable var store: LetterStore

    private static func dateLabel(_ value: String) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        guard let date = ISO8601DateFormatter().date(from: value + "T12:00:00Z") else { return value }
        return date.formatted(Date.FormatStyle(timeZone: calendar.timeZone).day().month(.wide).year())
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 16) {
                Text("Memories").font(Paper.question)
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
                            Eyebrow(Self.dateLabel(day.id))
                            Text(day.question).font(.system(.title2, design: .serif, weight: .semibold))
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
        .task(id: store.search + String(store.favouritesOnly)) {
            if !store.search.isEmpty {
                do { try await Task.sleep(for: .milliseconds(260)) } catch { return }
            }
            await store.loadHistory()
        }
        .refreshable { await store.loadHistory() }
    }
}

struct Us: View {
    @Bindable var store: LetterStore
    @AppStorage("appearance") private var appearance = "System"
    @State private var unpair = false
    @State private var deleting = false
    @State private var editing = false

    var body: some View {
        PageLayout(spacing: 16, top: 16) {
            if let state = store.snapshot, let pair = state.pair {
                NotesMark(size: 64)
                Text(state.me.name + " & " + pair.partner).font(Paper.question)
                if let date = ISO8601DateFormatter().date(from: pair.since) {
                    Hint("Paired on \(date.formatted(date: .long, time: .omitted))", symbol: "calendar")
                }
                Hint("Your shared day resets at midnight in \(pair.zone).", symbol: "clock")
                if pair.streak > 0 {
                    Hint("\(pair.streak) \(pair.streak == 1 ? "day" : "days") of notes together", symbol: "flame")
                }
                Divider()
                if editing {
                    TextField("First name", text: $store.name).entryField()
                    Primary("Save name", busy: store.busy) {
                        Task {
                            if await store.perform(.profile, ["name": store.name]) { editing = false }
                        }
                    }
                } else {
                    Button("Edit my name") { editing = true }.frame(minHeight: 44)
                }
                Picker("Appearance", selection: $appearance) {
                    ForEach(["System", "Light", "Dark"], id: \.self) { Text($0) }
                }
                .pickerStyle(.segmented)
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
                Button("Delete my account", role: .destructive) { deleting = true }
                    .frame(minHeight: 44)
                    .confirmationDialog("Permanently delete this account?", isPresented: $deleting, titleVisibility: .visible) {
                        Button("Delete account and history", role: .destructive) { Task { await store.deleteAccount() } }
                    } message: {
                        Text("Your account and shared notes will be deleted for both people. This cannot be undone.")
                    }
            }
        }
    }
}

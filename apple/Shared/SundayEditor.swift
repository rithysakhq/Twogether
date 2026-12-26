import SwiftUI
import TwogetherKit

struct SundayInvitation: View {
    @Bindable var store: LetterStore
    @State private var showing = false

    var body: some View {
        Button { showing = true } label: {
            HStack(spacing: 12) {
                NotesMark(size: 48)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Our Sunday Letter").font(.system(.title3, design: .serif, weight: .semibold))
                    Text("Make a letter from your favourite days.").font(.subheadline).foregroundStyle(Paper.muted)
                }
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").foregroundStyle(Paper.berry).accessibilityHidden(true)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).stationery(Paper.blush)
        .accessibilityLabel("Our Sunday Letter")
        .sheet(isPresented: $showing) {
            SundayEditor(store: store)
        }
    }
}

struct SundayEditor: View {
    @Environment(\.dynamicTypeSize) private var size
    @Bindable var store: LetterStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @FocusState private var typing: Bool
    @State private var week = "this"
    @State private var page: SundayLetter?
    @State private var draft = ""
    @State private var loading = true
    @State private var checking = false
    @State private var review = false
    @State private var discard = false
    @State private var warning: String?
    private let limit = 24_000
    private var dockReview: Bool {
        #if os(iOS)
        !typing && !size.isAccessibilitySize
        #else
        false
        #endif
    }

    var body: some View {
        NavigationStack {
            PageLayout(spacing: 16, top: 16) {
                if !review {
                    Picker("Choose a week", selection: $week) {
                        Text("Last week").tag("previous")
                        Text("This week").tag("this")
                    }.pickerStyle(.segmented).disabled(checking)
                }
                if loading {
                    ProgressView("Gathering your favourite days…")
                } else if let page, let snapshot = store.snapshot, let pair = snapshot.pair,
                          page.pairId == pair.id, page.author == snapshot.me.id {
                    Eyebrow("Week ending " + CivilDate.display(page.ending))
                    if page.entries.isEmpty {
                        NotesMark(size: 80)
                        Text("Which day would you keep?").font(Paper.title)
                        Text("Choose Favourite on a day you both answered. Its question and your words will go here.")
                            .foregroundStyle(Paper.muted)
                    } else {
                        editor(page, original: page.compose(from: snapshot.me.name, to: pair.partner))
                    }
                } else {
                    Text(store.message ?? "Couldn’t gather your favourites.").foregroundStyle(Paper.muted)
                    QuietButton("Try again") { Task { await loadWeek() } }
                }
            }
            .id(review)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if dockReview, !loading, !review, let page, !page.entries.isEmpty,
                   page.pairId == store.snapshot?.pair?.id, page.author == store.snapshot?.me.id {
                    reviewButton(page)
                        .frame(maxWidth: 620)
                        .padding(.horizontal, Paper.gutter).padding(.vertical, 8)
                        .frame(maxWidth: .infinity)
                        .background(Paper.page, ignoresSafeAreaEdges: [])
                }
            }
            .navigationTitle("Our Sunday Letter").compactTitle()
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }.accessibilityIdentifier("letter-done")
                }
                #if os(iOS)
                if review {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Edit") { review = false }
                            .accessibilityLabel("Back to editing")
                    }
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Finish editing") { typing = false }
                }
                #endif
            }
        }
        .frame(minWidth: 300, idealWidth: 560, minHeight: 300, idealHeight: 740)
        .tint(Paper.berry)
        .task(id: week) { await loadWeek() }
        .onDisappear { store.flushLetters() }
        .onChange(of: phase) { _, current in
            if current != .active { store.flushLetters() }
        }
        .overlay {
            if phase == .background { ZStack { Paper.page.ignoresSafeArea(); NotesMark() } }
        }
        .alert("Please check your letter", isPresented: Binding(
            get: { warning != nil }, set: { if !$0 { warning = nil } }
        )) { Button("OK") { warning = nil } } message: { Text(warning ?? "") }
    }

    private func reviewButton(_ page: SundayLetter) -> some View {
        Primary("Review for sharing", busy: checking) { Task { await check(page) } }
            .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
    }

    @ViewBuilder private func editor(_ page: SundayLetter, original: String) -> some View {
        if review {
            Label("Review before sharing", systemImage: "hand.raised").font(.headline)
            Text(verbatim: draft).font(size.readingLetter).lineSpacing(5)
                .fixedSize(horizontal: false, vertical: true).stationery()
            Text("Sharing sends a copy of this text that you can’t take back. Choose someone you trust.")
                .foregroundStyle(Paper.muted)
            ShareLink(item: draft) {
                Label("Open share sheet", systemImage: "square.and.arrow.up")
                    .font(.headline).foregroundStyle(Paper.onBerry)
                    .frame(maxWidth: .infinity, minHeight: 32)
            }.actionStyle()
            #if os(macOS)
            QuietButton("Back to editing") { review = false }
            #endif
        } else {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Your draft").font(.headline)
                    Spacer()
                    NotesMark(size: 32)
                }
                TextField("Write your letter", text: Binding(get: { draft }, set: { value in
                    guard value.unicodeScalars.count <= limit else {
                        warning = "Please keep your letter under 24,000 characters."
                        return
                    }
                    draft = value
                    store.editLetter(page, text: draft == original ? nil : draft)
                }), axis: .vertical)
                .textFieldStyle(.plain)
                .font(size.readingLetter).lineSpacing(2)
                .lineLimit(7...18)
                .frame(maxWidth: .infinity, alignment: .topLeading)
                .accessibilityLabel("Letter text").accessibilityIdentifier("sunday-text")
                .focused($typing).disabled(checking)
            }.stationery()
            Hint("Up to 12 drafts stay here until you sign out or unpair. Changing this week’s favourites resets its draft.", symbol: "lock")
            if !dockReview { reviewButton(page) }
            if draft != original {
                QuietButton("Start over") { discard = true }
                    .disabled(checking)
                    .confirmationDialog("Discard your edits?", isPresented: $discard, titleVisibility: .visible) {
                        Button("Restore the original", role: .destructive) {
                            draft = original
                            store.editLetter(page, text: nil)
                        }
                    }
            }
        }
    }

    private func loadWeek() async {
        review = false
        typing = false
        loading = true
        page = nil
        draft = ""
        let value = await store.sunday(week)
        guard !Task.isCancelled else { return }
        loading = false
        guard let value, let snapshot = store.snapshot, let pair = snapshot.pair else { return }
        page = value
        draft = store.savedLetter(value) ?? value.compose(from: snapshot.me.name, to: pair.partner)
    }

    private func check(_ previous: SundayLetter) async {
        typing = false
        checking = true
        defer { checking = false }
        guard let fresh = await store.sunday(week) else {
            warning = store.message ?? "Reconnect to review your letter."
            return
        }
        guard fresh == previous else {
            warning = "Your favourite days changed. We’ve gathered the latest version."
            await loadWeek()
            return
        }
        review = true
    }
}

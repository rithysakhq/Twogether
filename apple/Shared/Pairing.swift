import SwiftUI
import TwogetherKit

struct Pairing: View {
    @Bindable var store: LetterStore
    @State private var example = false
    @State private var joining = false
    @State private var preferences = false
    @AppStorage("appearance") private var appearance = "System"

    var body: some View {
        PageLayout(width: 500) {
            NotesMark(size: 76)
            Eyebrow("A place for two")
            Text("Welcome, \(store.name).").font(Paper.question)
            if joining {
                Text("Check that this code came from your partner. You’ll pair when you confirm below.").foregroundStyle(Paper.muted)
                TextField("Invitation code", text: $store.code)
                    #if os(iOS)
                    .textInputAutocapitalization(.characters)
                    #endif
                    .autocorrectionDisabled().fontDesign(.monospaced).entryField()
                    .accessibilityLabel("Invitation code")
                Primary("Pair with my partner", busy: store.busy) {
                    guard let code = InviteInput.manual(store.code) else { return }
                    Task { await store.perform(.join, ["code": code]) }
                }.disabled(InviteInput.manual(store.code) == nil)
                if !store.code.isEmpty && InviteInput.manual(store.code) == nil {
                    Hint("Use the ten letters and numbers in your invitation.", symbol: "info.circle")
                }
                QuietButton("Back") { store.code = ""; joining = false }
            } else {
                if let invite = store.invitation, invite.valid {
                    VStack(alignment: .leading, spacing: 16) {
                        Label("Waiting for your partner", systemImage: "envelope").font(.headline)
                        Text(invite.code).font(.system(.title, design: .monospaced, weight: .semibold))
                            .textSelection(.enabled).accessibilityIdentifier("invitation")
                            .accessibilityLabel(invite.code.map(String.init).joined(separator: " "))
                        if let expires = ISO8601DateFormatter().date(from: invite.expires) {
                            Text("Use once by \(expires.formatted(date: .abbreviated, time: .shortened)).")
                                .font(.subheadline).foregroundStyle(Paper.muted)
                        }
                        ShareLink(item: "Join me on Twogether. My one-time invitation code is " + invite.code + ".") {
                            Label("Share invitation", systemImage: "square.and.arrow.up")
                                .font(.headline).foregroundStyle(Paper.onBerry)
                                .frame(maxWidth: .infinity, minHeight: 32)
                        }.actionStyle()
                    }.stationery()
                    QuietButton("Cancel invitation") { Task { await store.perform(.cancelInvite) } }
                } else if store.snapshot?.invitationId != nil {
                    Text("You have a code on another device. Replacing it here will make the old code stop working.").foregroundStyle(Paper.muted)
                    Primary("Replace previous code", symbol: "envelope", busy: store.busy) {
                        Task { await store.perform(.invite) }
                    }
                    QuietButton("Cancel invitation") { Task { await store.perform(.cancelInvite) } }
                } else {
                    Text("Invite the one person you’d like to trade notes with. Your code works once and expires after a day.")
                        .lineSpacing(4).foregroundStyle(Paper.muted)
                    Primary("Create an invitation", symbol: "envelope", busy: store.busy) {
                        Task { await store.perform(.invite) }
                    }
                }
                QuietButton("Enter a partner’s code") { joining = true }
                Hint("Your shared day will start at midnight in the inviter’s time zone.", symbol: "clock")
                Divider()
                QuietButton("Explore an example") { example = true }
                QuietButton("Your account") { preferences = true }
            }
            QuietButton("Sign out") { Task { await store.signOut() } }
        }
        .onChange(of: store.incomingCode, initial: true) { _, offered in
            guard let offered else { return }
            store.incomingCode = nil
            store.code = offered
            example = false
            preferences = false
            joining = true
        }
        .sheet(isPresented: $preferences) {
            NavigationStack {
                PageLayout(width: 480) {
                    ProfileEditor(store: store)
                    Picker("Appearance", selection: $appearance) {
                        ForEach(["System", "Light", "Dark"], id: \.self) { Text($0) }
                    }.pickerStyle(.segmented)
                    ReadingPreference()
                    Divider()
                    AccountTools(store: store)
                    if let message = store.message { Hint(message, symbol: "info.circle") }
                }
                .navigationTitle("Your account").compactTitle()
                .toolbar { Button("Done") { preferences = false } }
            }.frame(minWidth: 300, idealWidth: 500, minHeight: 440, idealHeight: 610)
        }
        .sheet(isPresented: $example) {
            NavigationStack {
                PageLayout { DemoPage(sealed: false) }
                    .navigationTitle("Example").compactTitle()
                    .toolbar { Button("Done") { example = false } }
            }.frame(minWidth: 300, minHeight: 420)
        }
        .onAppear { if !store.code.isEmpty { joining = true } }
        .onChange(of: store.code) { _, value in if !value.isEmpty { joining = true } }
    }
}

import SwiftUI

@main
struct TwogetherMac: App {
    @State private var store = LetterStore()
    init() { ReminderRouter.shared.install() }
    var body: some Scene {
        Window("Twogether", id: "letters") {
            LetterWindow(store: store).frame(minWidth: 640, minHeight: 540)
        }
        .defaultSize(width: 900, height: 760)
        .commands {
            CommandMenu("Letters") {
                Button("Today") { store.section = .today }.keyboardShortcut("1")
                Button("Memories") { store.section = .memories }.keyboardShortcut("2")
                Button("Us") { store.section = .us }.keyboardShortcut("3")
                Divider()
                Button("Refresh") { Task { await store.refresh() } }.keyboardShortcut("r")
                Button("Send note") {
                    if store.section == .today, store.snapshot?.today?.state == .open {
                        Task { await store.submit() }
                    }
                }
                .keyboardShortcut(.return, modifiers: [.command])
                .disabled(!store.readyToSend || store.section != .today)
            }
        }
    }
}

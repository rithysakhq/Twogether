import SwiftUI

@main
struct TwogetherApp: App {
    @State private var store = LetterStore()
    init() { ReminderRouter.shared.install() }
    var body: some Scene {
        WindowGroup { LetterWindow(store: store) }
    }
}

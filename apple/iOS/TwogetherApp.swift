import SwiftUI

@main
struct TwogetherApp: App {
    @State private var store = LetterStore()
    var body: some Scene {
        WindowGroup { LetterWindow(store: store) }
    }
}

import SwiftUI

@main
struct TwogetherApp: App {
    @State private var store = LetterStore()
    init() {
        #if DEBUG && targetEnvironment(simulator)
        FrameGauge.shared.boot()
        #endif
        ReminderRouter.shared.install()
    }
    var body: some Scene {
        WindowGroup { LetterWindow(store: store) }
    }
}

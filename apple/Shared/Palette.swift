import SwiftUI

private final class StationeryAssets {}

enum Paper {
    static let assets = Bundle(for: StationeryAssets.self)
    static let page = Color("Paper", bundle: assets)
    static let sheet = Color("Sheet", bundle: assets)
    static let ink = Color("Ink", bundle: assets)
    static let muted = Color("Muted", bundle: assets)
    static let berry = Color("Berry", bundle: assets)
    static let onBerry = Color("OnBerry", bundle: assets)
    static let blush = Color("Blush", bundle: assets)
    static let teal = Color("Teal", bundle: assets)
    static let seam = Color("Seam", bundle: assets)
    static let danger = Color("Danger", bundle: assets)
    static let question: Font = .system(.largeTitle, design: .serif, weight: .semibold)
    static let title: Font = .system(.title, design: .serif, weight: .semibold)
    static let subhead: Font = .system(.headline, design: .default)
    static let gutter: CGFloat = 24
    static let small: CGFloat = 12
    static let corner: CGFloat = 20
}

struct ReadingPreference: View {
    @AppStorage("comfortableReading") private var large = false

    var body: some View {
        Toggle("Larger reading text", isOn: $large)
            .frame(minHeight: 44)
            .accessibilityHint("Enlarges questions, replies and letters on this device.")
    }
}

extension DynamicTypeSize {
    var readingBody: Font {
        #if os(macOS)
        if self >= .xxLarge { return .system(size: 19) }
        #endif
        return .body
    }

    var readingLetter: Font {
        #if os(macOS)
        if self >= .xxLarge { return .system(size: 20, design: .serif) }
        #endif
        return .system(.body, design: .serif)
    }

    var readingQuestion: Font {
        #if os(macOS)
        if self >= .xxLarge { return .system(size: 36, weight: .semibold, design: .serif) }
        #else
        if isAccessibilitySize { return .system(.title2, design: .serif, weight: .semibold) }
        #endif
        return Paper.question
    }
}

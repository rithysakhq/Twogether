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

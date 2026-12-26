import SwiftUI

enum Paper {
    static let page = Color("Paper")
    static let sheet = Color("Sheet")
    static let ink = Color("Ink")
    static let muted = Color("Muted")
    static let berry = Color("Berry")
    static let onBerry = Color("OnBerry")
    static let blush = Color("Blush")
    static let teal = Color("Teal")
    static let seam = Color("Seam")
    static let danger = Color("Danger")
    static let question: Font = .system(.largeTitle, design: .serif, weight: .semibold)
    static let title: Font = .system(.title, design: .serif, weight: .semibold)
    static let subhead: Font = .system(.headline, design: .default)
    static let gutter: CGFloat = 24
    static let small: CGFloat = 12
    static let corner: CGFloat = 20
}

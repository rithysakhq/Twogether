import SwiftUI
import TwogetherKit

struct NotesMark: View {
    var size: CGFloat = 88
    var body: some View {
        Image("Notes", bundle: Paper.assets).resizable().scaledToFit().frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

struct Eyebrow: View {
    let title: String
    init(_ value: String) { title = value }
    var body: some View {
        Text(title.uppercased()).font(.caption.weight(.bold)).tracking(1.4)
            .foregroundStyle(Paper.berry).fixedSize(horizontal: false, vertical: true)
    }
}

struct PageLayout<Content: View>: View {
    var width: CGFloat = 620
    var spacing: CGFloat = 20
    var top: CGFloat = 24
    @ViewBuilder let content: () -> Content
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: spacing, content: content)
                .frame(maxWidth: width, alignment: .leading)
                .padding(.horizontal, Paper.gutter).padding(.top, top).padding(.bottom, 32)
                .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Paper.page)
        .foregroundStyle(Paper.ink)
    }
}

struct SheetSurface: ViewModifier {
    @Environment(\.colorSchemeContrast) private var contrast
    var tone: Color = Paper.sheet
    func body(content: Content) -> some View {
        content.padding(20).frame(maxWidth: .infinity, alignment: .leading)
            .background(tone, in: .rect(cornerRadius: Paper.corner))
            .overlay {
                RoundedRectangle(cornerRadius: Paper.corner)
                    .strokeBorder(contrast == .increased ? Paper.muted : Paper.seam, lineWidth: 1)
            }
    }
}

extension View {
    func stationery(_ tone: Color = Paper.sheet) -> some View { modifier(SheetSurface(tone: tone)) }

    func entryField() -> some View {
        self.textFieldStyle(.plain).font(.body)
            .padding(.horizontal, 16).padding(.vertical, 14).frame(minHeight: 52)
            .background(Paper.sheet, in: .rect(cornerRadius: Paper.small))
            .overlay { RoundedRectangle(cornerRadius: Paper.small).strokeBorder(Paper.muted.opacity(0.62)) }
    }

    @ViewBuilder func compactTitle() -> some View {
        #if os(iOS)
        self.navigationBarTitleDisplayMode(.inline)
        #else
        self
        #endif
    }

    @ViewBuilder func actionStyle() -> some View {
        self.modifier(ActionChrome())
    }
}

/// Keep inactive windows and reduced-transparency controls legible even
/// when the system isn't compositing the glass material.
private struct ActionChrome: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.isEnabled) private var enabled
    #if os(macOS)
    @Environment(\.appearsActive) private var active
    #else
    private let active = true
    #endif

    func body(content: Content) -> some View {
        if reduceTransparency || contrast == .increased || !active || !enabled {
            content.buttonStyle(QuietSurface())
        } else if #available(iOS 26.0, macOS 26.0, *) {
            content.buttonStyle(.glassProminent).tint(Paper.berry).controlSize(.large)
        } else {
            content.buttonStyle(.borderedProminent).tint(Paper.berry).controlSize(.large)
        }
    }
}

private struct QuietSurface: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(enabled ? Paper.onBerry : Paper.muted)
            .padding(.horizontal, 18).padding(.vertical, 12)
            .background { Capsule().fill(enabled ? Paper.berry : Paper.sheet) }
            .overlay { Capsule().strokeBorder(enabled ? Paper.berry : Paper.seam) }
            .opacity(configuration.isPressed ? 0.82 : 1)
    }
}

struct Primary: View {
    @Environment(\.isEnabled) private var enabled
    let title: String
    let symbol: String?
    let busy: Bool
    let action: () -> Void

    init(_ title: String, symbol: String? = nil, busy: Bool = false, action: @escaping () -> Void) {
        self.title = title
        self.symbol = symbol
        self.busy = busy
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                if busy { ProgressView().controlSize(.small).tint(Paper.onBerry) }
                Text(title).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                if let symbol, !busy { Image(systemName: symbol).accessibilityHidden(true) }
            }
            .font(.headline).foregroundStyle(enabled ? Paper.onBerry : Paper.muted)
            .frame(maxWidth: .infinity, minHeight: 32)
        }
        .actionStyle().disabled(busy)
    }
}

struct QuietButton: View {
    let title: String
    let action: () -> Void
    init(_ title: String, action: @escaping () -> Void) {
        self.title = title
        self.action = action
    }
    var body: some View {
        Button(action: action) {
            Text(title).font(.body.weight(.medium)).foregroundStyle(Paper.berry)
                .frame(maxWidth: .infinity, minHeight: 44)
        }.buttonStyle(.plain)
    }
}

struct Note: View {
    @Environment(\.dynamicTypeSize) private var size
    let author: String
    let bodyText: String
    var theirs = false
    var reaction: String?
    var voice = false
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            let stacked = size >= .xxLarge || author.count > 18
            let labels = stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                                 : AnyLayout(HStackLayout(spacing: 8))
            labels {
                Text(author).font(.headline).foregroundStyle(theirs ? Paper.teal : Paper.berry)
                    .fixedSize(horizontal: false, vertical: true)
                if !stacked { Spacer() }
                if let reaction {
                    Label(reaction == "heart" ? "Loved" : reaction == "talk" ? "Let’s talk" : "Made me smile",
                          systemImage: reaction == "heart" ? "heart.fill" : reaction == "talk" ? "bubble" : "face.smiling")
                        .font(.footnote).foregroundStyle(Paper.muted)
                }
            }
            if !bodyText.isEmpty {
                Text(verbatim: bodyText).font(size.readingBody).lineSpacing(4).fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            }
            if voice { Label("Voice note", systemImage: "waveform").foregroundStyle(Paper.teal) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .stationery()
        .accessibilityElement(children: .combine)
    }
}

struct Hint: View {
    let text: String
    let symbol: String
    init(_ text: String, symbol: String = "lock") {
        self.text = text
        self.symbol = symbol
    }
    var body: some View {
        Label(text, systemImage: symbol).font(.subheadline).foregroundStyle(Paper.muted)
            .fixedSize(horizontal: false, vertical: true)
    }
}

import SwiftUI

extension Color {
    /// The accent at 12%: the only fill behind symbols and inside cards.
    static var wash: Color { .accentColor.opacity(0.12) }
}

/// SF Rounded for headings only; body, tables and controls stay in standard SF.
extension Font {
    static let roundedLargeTitle = Font.system(.largeTitle, design: .rounded, weight: .semibold)
    static let roundedTitle = Font.system(.title2, design: .rounded, weight: .semibold)
    static let roundedHeadline = Font.system(.headline, design: .rounded, weight: .semibold)
}

private struct CardModifier: ViewModifier {
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        content
            .padding(18)
            .background(Color.wash, in: shape)
            .overlay {
                if contrast == .increased { shape.stroke(Color.primary) }
            }
    }
}

extension View {
    func card() -> some View { modifier(CardModifier()) }
}

/// A symbol in a soft circle.
struct SymbolBadge: View {
    let symbol: String
    var size: CGFloat = 36

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.45, weight: .medium))
            .symbolRenderingMode(.hierarchical)
            .foregroundStyle(Color.accentColor)
            .frame(width: size, height: size)
            .background(Color.wash, in: .circle)
            .accessibilityHidden(true)
    }
}

/// The one primary button of a screen or card, as wide as its container.
struct PrimaryButton: View {
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title).frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
    }
}

/// One friendly card for "nothing here yet" situations.
struct EmptyState<Actions: View>: View {
    let symbol: String
    let title: String
    let message: String
    @ViewBuilder var actions: Actions

    init(symbol: String, title: String, message: String,
         @ViewBuilder actions: () -> Actions = { EmptyView() }) {
        self.symbol = symbol
        self.title = title
        self.message = message
        self.actions = actions()
    }

    var body: some View {
        VStack(spacing: 14) {
            SymbolBadge(symbol: symbol, size: 56)
            Text(title)
                .font(.roundedTitle)
                .accessibilityAddTraits(.isHeader)
            Text(message)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            actions
        }
        .frame(maxWidth: 280)
        .card()
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

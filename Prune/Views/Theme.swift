import SwiftUI

/// The look is monochrome: ink follows the text colour, so it is near-black in
/// light mode and near-white in dark mode. Nothing is told apart by hue.
extension Color {
    static var ink: Color { .primary }
    /// What sits on top of ink.
    static var onInk: Color { Color(nsColor: .windowBackgroundColor) }
    /// The only fill behind symbols and inside cards.
    static var wash: Color { .primary.opacity(0.06) }
    /// Hairlines between rows.
    static var hairline: Color { .primary.opacity(0.12) }
}

/// Every gap and inset in the app comes from this scale: 2, 4, 6, 8, 12, 16, 20, 24.
enum Space {
    /// Between a label and its dot or icon.
    static let tight: CGFloat = 6
    /// Between lines that belong together.
    static let small: CGFloat = 8
    /// Between rows, and between a heading and its content.
    static let medium: CGFloat = 12
    /// Inside cards, and between cards.
    static let card: CGFloat = 16
    /// Around the content of a sheet.
    static let sheet: CGFloat = 20
    /// Around the content of a window, and between its sections.
    static let page: CGFloat = 24
}

/// Headings are bold system type; body, tables and controls stay standard.
extension Font {
    static let displayTitle = Font.system(.largeTitle, weight: .bold)
    static let sectionTitle = Font.system(.title2, weight: .bold)
    static let sectionHeadline = Font.system(.headline, weight: .semibold)
}

/// How much is at stake, shown by how full the dot is: empty for Safe, half
/// for Review, solid for Has work. Always shown next to a word.
struct RiskDot: View {
    let risk: Risk
    var size: CGFloat = 9

    var body: some View {
        ZStack {
            switch risk {
            case .safe: EmptyView()
            case .review: Circle().trim(from: 0.25, to: 0.75).fill(Color.ink)
            case .hasWork: Circle().fill(Color.ink)
            }
            Circle().strokeBorder(Color.ink, lineWidth: 1.5)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// A solid ink button: the one primary action of a screen or sheet.
struct SolidButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .fontWeight(.semibold)
            .foregroundStyle(Color.onInk)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(Color.ink.opacity(configuration.isPressed ? 0.75 : 1),
                        in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .opacity(isEnabled ? 1 : 0.4)
            .pressFeel(configuration.isPressed)
            .contentShape(Rectangle())
    }
}

/// A soft filled button for everything that isn't the one primary action.
struct QuietButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .fontWeight(.medium)
            .foregroundStyle(Color.ink)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(Color.ink.opacity(configuration.isPressed ? 0.2 : 0.1),
                        in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .opacity(isEnabled ? 1 : 0.4)
            .pressFeel(configuration.isPressed)
            .contentShape(Rectangle())
    }
}

/// Animates a change unless the user has asked for less motion.
private struct Motion<Value: Equatable>: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let animation: Animation
    let value: Value

    func body(content: Content) -> some View {
        content.animation(reduceMotion ? nil : animation, value: value)
    }
}

extension View {
    func motion<Value: Equatable>(_ animation: Animation = .smooth(duration: 0.45), value: Value) -> some View {
        modifier(Motion(animation: animation, value: value))
    }

    /// A button sinks slightly the instant it is pressed.
    func pressFeel(_ isPressed: Bool) -> some View {
        scaleEffect(isPressed ? 0.97 : 1).animation(.snappy(duration: 0.15), value: isPressed)
    }
}

/// An outlined button, for the destructive action that must never look like the default.
struct OutlineButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
        configuration.label
            .fontWeight(.semibold)
            .foregroundStyle(Color.ink)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(Color.ink.opacity(configuration.isPressed ? 0.1 : 0), in: shape)
            .overlay(shape.strokeBorder(Color.ink, lineWidth: 1.5))
            .opacity(isEnabled ? 1 : 0.4)
            .pressFeel(configuration.isPressed)
            .contentShape(Rectangle())
    }
}

private struct CardModifier: ViewModifier {
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        content
            .padding(Space.card)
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
            .foregroundStyle(Color.ink)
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
        .buttonStyle(SolidButtonStyle())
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
        VStack(spacing: 16) {
            SymbolBadge(symbol: symbol, size: 56)
            Text(title)
                .font(.sectionTitle)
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

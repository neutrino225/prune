import SwiftUI

/// How cautious to be about removing an item. Ordered from least to most.
enum Risk: Int, Sendable, Comparable {
    /// Regenerable or provably merged. Pre-ticked.
    case safe
    /// Probably fine but has a cost, or is recent. Not pre-ticked.
    case review
    /// Holds work that could be lost. Not pre-ticked and confirmed again at clean time.
    case hasWork

    var title: String {
        switch self {
        case .safe: "Safe"
        case .review: "Review"
        case .hasWork: "Has work"
        }
    }

    var symbol: String {
        switch self {
        case .safe: "checkmark.circle"
        case .review: "exclamationmark.triangle"
        case .hasWork: "hand.raised"
        }
    }

    /// Status colour; always shown with `symbol` and a word.
    var tint: Color {
        switch self {
        case .safe: .green
        case .review: .orange
        case .hasWork: .red
        }
    }

    static func < (lhs: Risk, rhs: Risk) -> Bool { lhs.rawValue < rhs.rawValue }
}

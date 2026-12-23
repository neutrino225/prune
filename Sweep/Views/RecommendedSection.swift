import SwiftUI

/// Up to three concrete safe wins, one idea per card.
struct RecommendedSection: View {
    let model: AppModel

    var body: some View {
        let recommendations = model.recommendations
        if !recommendations.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text("Easy wins").font(.roundedHeadline).accessibilityAddTraits(.isHeader)
                HStack(alignment: .top, spacing: 12) {
                    ForEach(recommendations) { recommendation in
                        card(recommendation)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func card(_ recommendation: Recommendation) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            SymbolBadge(symbol: recommendation.category.symbol)
            Text(recommendation.title)
                .font(.roundedHeadline)
                .monospacedDigit()
            Text(recommendation.detail)
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            // Secondary: the screen's one primary button is Free Up in the toolbar.
            Button {
                model.sidebar = .category(recommendation.category)
            } label: {
                Text("Review").frame(maxWidth: .infinity)
            }
            .controlSize(.large)
            .accessibilityLabel("Review \(recommendation.category.title)")
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .card()
    }
}

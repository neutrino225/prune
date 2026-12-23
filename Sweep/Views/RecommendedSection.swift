import SwiftUI

/// Up to three concrete safe wins, one per row.
struct RecommendedSection: View {
    let model: AppModel

    var body: some View {
        let recommendations = model.recommendations
        if !recommendations.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text("Easy wins").font(.sectionHeadline).accessibilityAddTraits(.isHeader)
                VStack(spacing: 0) {
                    ForEach(recommendations) { recommendation in
                        row(recommendation)
                        Rectangle().fill(Color.hairline).frame(height: 1)
                    }
                }
            }
        }
    }

    private func row(_ recommendation: Recommendation) -> some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text(recommendation.title)
                    .fontWeight(.medium)
                    .monospacedDigit()
                Text(recommendation.detail)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            // Secondary: the screen's one primary button is Free Up in the toolbar.
            Button("Review") { model.sidebar = .category(recommendation.category) }
                .accessibilityLabel("Review \(recommendation.category.title)")
        }
        .padding(.vertical, 10)
    }
}

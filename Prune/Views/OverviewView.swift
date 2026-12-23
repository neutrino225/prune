import SwiftUI

struct OverviewView: View {
    let model: AppModel
    @State private var showHistory = false

    var body: some View {
        Group {
            if !model.hasScanned {
                EmptyState(symbol: "sparkles", title: "Make some room",
                           message: "Prune looks for space your developer tools no longer need. "
                               + "Scanning only reads, and you choose what goes.") {
                    PrimaryButton(title: "Scan My Mac") { model.scan() }
                }
            } else {
                results
            }
        }
        .navigationTitle("Overview")
        .sheet(isPresented: $showHistory) {
            HistorySheet(history: model.history) { showHistory = false }
        }
    }

    private var results: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                header
                if let disk = model.disk {
                    CapacityBar(disk: disk, shares: model.shares)
                }
                SummaryTiles(model: model) { showHistory = true }
                CardPair {
                    AgentsCard(model: model)
                } second: {
                    ProjectsCard(model: model)
                }
                CardPair {
                    AgeCard(model: model)
                } second: {
                    TrendCard(model: model) { showHistory = true }
                }
                categories
            }
            .padding(28)
            .frame(maxWidth: 920, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
    }

    private var header: some View {
        let safe = model.allItems.filter { $0.isRemovable && $0.risk == .safe }.dedupedSize
        return VStack(alignment: .leading, spacing: 6) {
            Text(model.reclaimable > 0 ? "Free up to \(model.reclaimable.byteText)" : "Looking around")
                .font(.displayTitle)
                .tracking(-0.5)
                .monospacedDigit()
                .contentTransition(.numericText())
                .motion(value: model.reclaimable)
                .accessibilityAddTraits(.isHeader)
            Text(model.isScanning
                 ? "Still scanning. You can look through results as they arrive."
                 : "\(safe.byteText) is safe to remove now. Look through the rest when you like.")
                .monospacedDigit()
                .foregroundStyle(.secondary)
            if !model.isScanning, let memory {
                Text(memory)
                    .font(.callout)
                    .monospacedDigit()
                    .foregroundStyle(.tertiary)
            }
        }
    }

    /// When these results were gathered, and what Prune has freed so far.
    private var memory: String? {
        var parts: [String] = []
        if let scannedAt = model.scannedAt {
            let age = Date.now.timeIntervalSince(scannedAt)
            parts.append(age < 90 ? "Scanned just now"
                : "Scanned \(scannedAt.formatted(.relative(presentation: .named)))")
        }
        let cleans = model.history.cleans.count
        if cleans > 0 {
            parts.append("\(model.history.totalFreed.byteText) freed with Prune over \(cleans) \(cleans == 1 ? "clean-up" : "clean-ups")")
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private var categories: some View {
        let scanned = ItemCategory.allCases.filter { model.states[$0] != nil }
        let shares = Dictionary(uniqueKeysWithValues: model.shares.map { ($0.category, $0) })
        return VStack(alignment: .leading, spacing: 10) {
            Text("Where it is").font(.sectionHeadline).accessibilityAddTraits(.isHeader)
            VStack(spacing: 0) {
                ForEach(scanned) { category in
                    CategoryRow(model: model, category: category, share: shares[category])
                    Rectangle().fill(Color.hairline).frame(height: 1)
                }
            }
            Text("A folder inside a worktree counts once, under Git Worktrees.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

/// Name, share bar, percentage of reclaimable, size.
private struct CategoryRow: View {
    let model: AppModel
    let category: ItemCategory
    let share: CategoryShare?

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: category.symbol)
                .frame(width: 20)
                .accessibilityHidden(true)
            Text(category.title)
                .frame(width: 130, alignment: .leading)
            switch model.states[category] {
            case .done where category != .largeFolders:
                let fraction = share?.fraction ?? 0
                ProgressView(value: fraction)
                    .tint(Color.ink)
                    .accessibilityHidden(true)
                Text(fraction, format: .percent.precision(.fractionLength(0)))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .frame(width: 44, alignment: .trailing)
                    .accessibilityLabel("\(Int((fraction * 100).rounded())) percent of the total")
                size(share?.bytes ?? 0)
            case .done:
                Spacer()
                Text("View only").foregroundStyle(.secondary)
                size(model.reclaimable(in: category))
            case .scanning:
                Spacer()
                ProgressView().controlSize(.small).accessibilityLabel("Scanning")
            case .unavailable(let problem):
                Spacer()
                Text(problem.kind == .daemonStopped ? "Not running" : "Not available")
                    .foregroundStyle(.secondary)
            default:
                Spacer()
                Text("Not scanned yet").foregroundStyle(.secondary)
            }
            Button("View") { model.sidebar = .category(category) }
                .buttonStyle(QuietButtonStyle())
                .accessibilityLabel("View \(category.title)")
        }
        .padding(.vertical, 8)
    }

    private func size(_ bytes: Int64) -> some View {
        Text(bytes.byteText)
            .monospacedDigit()
            .frame(width: 80, alignment: .trailing)
    }
}

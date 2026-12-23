import Charts
import SwiftUI

/// A titled card with a one-line takeaway, its content, and its actions along the bottom.
private struct InsightCard<Content: View, Actions: View>: View {
    let title: String
    let takeaway: String
    @ViewBuilder var content: Content
    @ViewBuilder var actions: Actions

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.sectionHeadline).accessibilityAddTraits(.isHeader)
                Text(takeaway)
                    .font(.callout)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            content
            Spacer(minLength: 0)
            HStack(spacing: 8) { actions }.buttonStyle(QuietButtonStyle())
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .card()
    }
}

/// Two cards side by side at the same height, or stacked when the window is narrow.
struct CardPair<First: View, Second: View>: View {
    @ViewBuilder var first: First
    @ViewBuilder var second: Second

    /// Charts have no natural width, so the pair measures the space itself.
    /// Only the answer is kept, so resizing redraws the cards when it flips and not on every frame.
    @State private var isWide = true

    var body: some View {
        Group {
            if isWide {
                HStack(alignment: .top, spacing: 16) {
                    first
                    second
                }
                .fixedSize(horizontal: false, vertical: true)
            } else {
                VStack(spacing: 16) {
                    first
                    second
                }
            }
        }
        .frame(maxWidth: .infinity)
        .onGeometryChange(for: Bool.self) { $0.size.width >= 656 } action: { isWide = $0 }
    }
}

/// A row with a name, a size, and a bar split into Safe (solid) and the rest (faded).
private struct SplitBarRow: View {
    let name: String
    let detail: String
    let bytes: Int64
    let safeBytes: Int64
    let largest: Int64
    /// Bars grow in from nothing when the card first appears.
    @State private var shown = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(name).fontWeight(.medium).lineLimit(1).truncationMode(.middle)
                Text(detail).foregroundStyle(.secondary).lineLimit(1)
                Spacer(minLength: 8)
                Text(bytes.byteText).monospacedDigit()
            }
            GeometryReader { proxy in
                let scale = shown ? proxy.size.width / CGFloat(max(largest, 1)) : 0
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.wash)
                    Capsule().fill(Color.ink.opacity(0.35)).frame(width: max(CGFloat(bytes) * scale, shown ? 4 : 0))
                    if safeBytes > 0 {
                        Capsule().fill(Color.ink).frame(width: max(CGFloat(safeBytes) * scale, shown ? 4 : 0))
                    }
                }
            }
            .frame(height: 7)
            .motion(value: shown)
            .motion(value: bytes)
        }
        .onAppear { shown = true }
        .help("\(safeBytes.byteText) safe to remove, \(max(bytes - safeBytes, 0).byteText) to look at first")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(name), \(detail), \(bytes.byteText), of which \(safeBytes.byteText) is safe to remove")
    }
}

private struct BarLegend: View {
    var body: some View {
        HStack(spacing: 16) {
            key("Safe", opacity: 1)
            key("Review or has work", opacity: 0.35)
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .accessibilityHidden(true)
    }

    private func key(_ text: String, opacity: Double) -> some View {
        HStack(spacing: 6) {
            RoundedRectangle(cornerRadius: 2).fill(Color.ink.opacity(opacity)).frame(width: 8, height: 8)
            Text(text)
        }
    }
}

// MARK: - Tiles

struct SummaryTiles: View {
    let model: AppModel
    let showHistory: () -> Void

    var body: some View {
        let removable = model.allItems.filter(\.isRemovable)
        let safe = removable.filter { $0.risk == .safe }
        let rest = removable.filter { $0.risk != .safe }
        // Safe to remove leads; the other two sit beside it, smaller.
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: 16) {
                safeTile(safe).frame(minWidth: 280)
                VStack(spacing: 16) { reviewTile(safe: safe, rest: rest); historyTile }.frame(width: 300)
            }
            .fixedSize(horizontal: false, vertical: true)
            VStack(spacing: 16) { safeTile(safe); reviewTile(safe: safe, rest: rest); historyTile }
        }
        .buttonStyle(QuietButtonStyle())
    }

    private func safeTile(_ safe: [Item]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                RiskDot(risk: .safe)
                Text("Safe to remove").font(.sectionHeadline)
            }
            Text(safe.dedupedSize.byteText)
                .font(.system(size: 46, weight: .bold))
                .tracking(-1)
                .monospacedDigit()
                .contentTransition(.numericText())
                .motion(value: safe.dedupedSize)
            Text(safe.isEmpty
                 ? "Nothing is safe to remove without a look first."
                 : "\(safe.count) \(safe.count == 1 ? "item" : "items") nothing depends on. They come back on their own if needed.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            Button(model.checked.isEmpty ? "Free Up Space…" : "Free Up \(model.checkedSize.byteText)…") { model.requestClean() }
                .buttonStyle(SolidButtonStyle())
                .disabled(!model.canClean)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .card()
        .accessibilityElement(children: .contain)
    }

    private func reviewTile(safe: [Item], rest: [Item]) -> some View {
        sideTile(risk: .review, title: "Worth a look", bytes: max(model.reclaimable - safe.dedupedSize, 0),
                 note: "\(rest.count) \(rest.count == 1 ? "item" : "items")") {
            Button("Review") { model.sidebar = .category(largestCategory(of: rest)) }.disabled(rest.isEmpty)
        }
    }

    private var historyTile: some View {
        sideTile(risk: nil, title: "Freed with Prune", bytes: model.history.totalFreed, note: historyNote) {
            Button("History", action: showHistory).disabled(model.history.cleans.isEmpty)
        }
    }

    private var historyNote: String {
        let cleans = model.history.cleans
        guard let last = cleans.last else { return "Nothing yet" }
        return "\(cleans.count) \(cleans.count == 1 ? "clean-up" : "clean-ups"), latest "
            + (Date.now.timeIntervalSince(last.date) < 3600 ? "just now" : last.date.formatted(.relative(presentation: .named)))
    }

    private func largestCategory(of items: [Item]) -> ItemCategory {
        Dictionary(grouping: items, by: \.category)
            .max { $0.value.dedupedSize < $1.value.dedupedSize }?.key ?? .worktrees
    }

    private func sideTile(
        risk: Risk?, title: String, bytes: Int64, note: String, @ViewBuilder action: () -> some View
    ) -> some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    if let risk { RiskDot(risk: risk) }
                    Text(title).font(.sectionHeadline)
                }
                Text(bytes.byteText)
                    .font(.system(.title2, weight: .bold))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .motion(value: bytes)
                Text(note).font(.callout).foregroundStyle(.secondary).lineLimit(2)
            }
            Spacer(minLength: 0)
            action()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
        .accessibilityElement(children: .contain)
    }
}

// MARK: - Cards

struct AgentsCard: View {
    let model: AppModel

    var body: some View {
        let worktrees = model.items[.worktrees] ?? []
        let groups = Insights.agents(worktrees)
        let agentMade = groups.filter(\.isAgent)
        let safeIDs = agentMade.flatMap(\.safeIDs)
        let safeBytes = agentMade.reduce(0) { $0 + $1.safeBytes }
        InsightCard(title: "Coding agents", takeaway: takeaway(groups, total: worktrees.count, safe: safeIDs.count)) {
            if groups.isEmpty {
                Text("No worktrees found.").foregroundStyle(.secondary)
            } else {
                VStack(spacing: 12) {
                    ForEach(groups) { group in
                        SplitBarRow(
                            name: group.name, detail: "\(group.count) \(group.count == 1 ? "worktree" : "worktrees")",
                            bytes: group.bytes, safeBytes: group.safeBytes, largest: groups.map(\.bytes).max() ?? 1)
                    }
                }
                BarLegend()
            }
        } actions: {
            Button("Review All") { model.sidebar = .category(.worktrees) }.disabled(worktrees.isEmpty)
            if !safeIDs.isEmpty {
                Button("Remove \(safeIDs.count) Safe (\(safeBytes.byteText))…") { model.requestClean(only: safeIDs) }
                    .buttonStyle(SolidButtonStyle())
                    .disabled(model.isScanning || model.isCleaning)
            }
        }
    }

    private func takeaway(_ groups: [AgentGroup], total: Int, safe: Int) -> String {
        let made = groups.filter(\.isAgent).reduce(0) { $0 + $1.count }
        guard total > 0 else { return "Worktrees that Claude Code, Cursor and Codex create show up here." }
        guard made > 0 else { return "None of your \(total) worktrees were made by a coding agent." }
        let lead = "\(made) of your \(total) worktrees were made by an agent."
        return safe > 0 ? "\(lead) \(safe) \(safe == 1 ? "is" : "are") finished and safe to remove." : lead
    }
}

struct TrendCard: View {
    let model: AppModel
    let showHistory: () -> Void
    /// The day under the pointer.
    @State private var hovered: Date?

    var body: some View {
        let samples = model.history.samples.filter { Date.now.timeIntervalSince($0.date) <= 30 * 86_400 }
        InsightCard(title: "Free space, last 30 days", takeaway: takeaway) {
            // A line needs scans on different days; minutes apart it is just noise.
            if (samples.last?.date.timeIntervalSince(samples.first?.date ?? .now) ?? 0) < 86_400 {
                VStack(spacing: 6) {
                    Image(systemName: "chart.xyaxis.line").font(.title2).foregroundStyle(.secondary)
                    Text("Prune notes your free space each time you scan. The chart fills in over the next few days.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity, minHeight: 130)
            } else {
                Chart {
                    ForEach(samples, id: \.date) { sample in
                        LineMark(x: .value("Day", sample.date), y: .value("Free", gigabytes(sample.free)))
                            .foregroundStyle(Color.ink)
                            .lineStyle(StrokeStyle(lineWidth: 2, lineJoin: .round))
                    }
                    if let hovered, let near = samples.min(by: {
                        abs($0.date.timeIntervalSince(hovered)) < abs($1.date.timeIntervalSince(hovered))
                    }) {
                        PointMark(x: .value("Day", near.date), y: .value("Free", gigabytes(near.free)))
                            .foregroundStyle(Color.ink)
                            .annotation(position: .top, overflowResolution: .init(x: .fit(to: .chart), y: .disabled)) {
                                Text("\(near.free.byteText) free, \(near.date.formatted(.dateTime.day().month(.abbreviated)))")
                                    .font(.caption).monospacedDigit()
                                    .padding(.horizontal, 6).padding(.vertical, 4)
                                    .background(Color.onInk, in: RoundedRectangle(cornerRadius: 5))
                            }
                    }
                    ForEach(model.history.cleans.filter { Date.now.timeIntervalSince($0.date) <= 30 * 86_400 }) { clean in
                        RuleMark(x: .value("Clean-up", clean.date))
                            .foregroundStyle(Color.ink.opacity(0.35))
                            .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                    }
                }
                .chartXSelection(value: $hovered)
                .chartYScale(domain: domain(samples))
                .chartYAxis { AxisMarks(values: .automatic(desiredCount: 4)) { value in
                    AxisGridLine().foregroundStyle(Color.hairline)
                    AxisValueLabel {
                        if let amount = value.as(Double.self) {
                            Text("\(amount.formatted(.number.precision(.fractionLength(0...1)))) GB")
                        }
                    }
                } }
                .chartXAxis { AxisMarks(values: .automatic(desiredCount: 3)) { _ in
                    AxisValueLabel(format: .dateTime.day().month(.abbreviated))
                } }
                .frame(height: 130)
                .accessibilityLabel("Free space at each scan over the last 30 days")
                Text("Dashed lines are clean-ups with Prune.").font(.caption).foregroundStyle(.secondary)
            }
        } actions: {
            Button("See History", action: showHistory).disabled(model.history.cleans.isEmpty)
        }
    }

    private func gigabytes(_ bytes: Int64) -> Double { Double(bytes) / 1_000_000_000 }

    /// A little room above and below the line, so small changes are visible.
    private func domain(_ samples: [SpaceSample]) -> ClosedRange<Double> {
        let values = samples.map { gigabytes($0.free) }
        let low = values.min() ?? 0, high = values.max() ?? 1
        let margin = max((high - low) * 0.25, 1)
        return max(low - margin, 0)...(high + margin)
    }

    private var takeaway: String {
        guard let trend = Insights.trend(model.history.samples) else {
            return model.disk.map { "\($0.free.byteText) free right now." } ?? "How quickly your disk fills up."
        }
        guard trend.bytesPerDay >= 50_000_000 else { return "Your free space has held steady." }
        let rate = "You lose about \(Int64(trend.bytesPerDay).byteText) a day."
        guard let days = trend.daysUntilFull else { return rate }
        let weeks = Int((days / 7).rounded())
        return weeks > 26 ? rate : "\(rate) At this pace the disk is full in about \(max(weeks, 1)) \(weeks <= 1 ? "week" : "weeks")."
    }
}

struct AgeCard: View {
    let model: AppModel

    var body: some View {
        let buckets = Insights.ages(model.allItems)
        let old = buckets.suffix(2).reduce(0) { $0 + $1.bytes }
        let oldSafe = Insights.oldSafeIDs(model.allItems)
        let oldSafeBytes = model.allItems.filter { oldSafe.contains($0.id) }.dedupedSize
        InsightCard(
            title: "How long it has sat there",
            takeaway: old > 0 ? "\(old.byteText) hasn’t been touched in over a month." : "Nothing here is older than a month."
        ) {
            Chart(Array(buckets.enumerated()), id: \.element.id) { index, bucket in
                BarMark(x: .value("Age", bucket.label), y: .value("Size", Double(bucket.bytes) / 1_000_000_000))
                    .foregroundStyle(Color.ink.opacity(0.3 + 0.23 * Double(index)))
                    .cornerRadius(5)
                    .annotation(position: .top) {
                        Text(bucket.bytes.byteText).font(.caption).monospacedDigit().foregroundStyle(.secondary)
                    }
            }
            .chartYAxis(.hidden)
            .chartXAxis { AxisMarks { _ in AxisValueLabel() } }
            .chartXScale(domain: Insights.ageLabels)
            .frame(height: 140)
            .accessibilityLabel("Removable space by how long ago it was last used")
        } actions: {
            if oldSafe.isEmpty {
                Button("Review Dependencies") { model.sidebar = .category(.dependencies) }
            } else {
                Button("Free Up \(oldSafeBytes.byteText) of Old Safe Items…") { model.requestClean(only: oldSafe) }
                    .disabled(model.isScanning || model.isCleaning)
            }
        }
    }
}

struct ProjectsCard: View {
    let model: AppModel

    var body: some View {
        let projects = Insights.projects(model.items)
        InsightCard(title: "Biggest projects", takeaway: "Where the removable space is, by project.") {
            if projects.isEmpty {
                Text("No projects with removable space.").foregroundStyle(.secondary)
            } else {
                VStack(spacing: 12) {
                    ForEach(projects) { project in
                        SplitBarRow(name: project.name, detail: project.detail, bytes: project.bytes,
                                    safeBytes: project.safeBytes, largest: projects.first?.bytes ?? 1)
                    }
                }
            }
        } actions: {
            if let top = projects.first {
                Button("Review \(top.name)") { model.review(project: top) }
            }
        }
    }
}

// MARK: - History

struct HistorySheet: View {
    let history: History
    let done: () -> Void
    @State private var open: Set<UUID> = []

    var body: some View {
        VStack(alignment: .leading, spacing: Space.card) {
            VStack(alignment: .leading, spacing: Space.tight) {
                Text("\(history.totalFreed.byteText) freed").font(.sectionTitle).monospacedDigit()
                    .accessibilityAddTraits(.isHeader)
                Text("Everything Prune has removed on this Mac.").foregroundStyle(.secondary)
            }
            // Short histories show whole; long ones scroll inside the card.
            ViewThatFits(in: .vertical) {
                cleans
                ScrollView { cleans }
            }
            .frame(maxHeight: 400)
            .padding(.horizontal, Space.card)
            .padding(.vertical, Space.small)
            .background(Color.wash, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            HStack {
                Spacer()
                Button("Done", action: done).buttonStyle(SolidButtonStyle()).keyboardShortcut(.defaultAction)
            }
        }
        .padding(Space.sheet)
        .frame(width: 520)
        .onAppear { if let latest = history.cleans.last { open = [latest.id] } }
    }

    private var cleans: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(history.cleans.reversed().enumerated()), id: \.element.id) { index, clean in
                if index > 0 { Rectangle().fill(Color.hairline).frame(height: 1) }
                Button {
                    if !open.insert(clean.id).inserted { open.remove(clean.id) }
                } label: {
                    HStack(spacing: Space.small) {
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .rotationEffect(.degrees(open.contains(clean.id) ? 90 : 0))
                            .frame(width: 12)
                        Text(clean.date.formatted(date: .abbreviated, time: .shortened)).fontWeight(.semibold)
                        Text("\(clean.entries.count) \(clean.entries.count == 1 ? "item" : "items")")
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text((clean.freed + clean.trashed).byteText).monospacedDigit().fontWeight(.semibold)
                    }
                    .padding(.vertical, Space.small)
                    .padding(.horizontal, Space.small)
                    .contentShape(Rectangle())
                    .hoverHighlight()
                    .padding(.horizontal, -Space.small)
                }
                .buttonStyle(.plain)
                .accessibilityHint(open.contains(clean.id) ? "Hides the items" : "Shows the items")
                if open.contains(clean.id) {
                    ForEach(Array(clean.entries.enumerated()), id: \.offset) { _, entry in
                        HStack(alignment: .firstTextBaseline, spacing: Space.medium) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(entry.title).lineLimit(1).truncationMode(.middle)
                                Text(entry.subtitle.isEmpty ? entry.category.title : entry.subtitle)
                                    .font(.callout).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                            }
                            Spacer(minLength: 0)
                            Text(entry.freed.byteText).monospacedDigit().foregroundStyle(.secondary)
                        }
                        .padding(.vertical, Space.tight)
                        .padding(.leading, Space.sheet)
                        .accessibilityElement(children: .combine)
                    }
                }
            }
        }
        .motion(.snappy(duration: 0.2), value: open)
    }
}

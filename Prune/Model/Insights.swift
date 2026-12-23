import Foundation

/// Worktrees grouped by what created them.
struct AgentGroup: Identifiable, Equatable {
    var name: String
    var isAgent: Bool
    var count: Int
    var bytes: Int64
    var safeBytes: Int64
    /// Removable Safe worktrees in this group.
    var safeIDs: [String]
    var id: String { name }
}

struct AgeBucket: Identifiable, Equatable {
    var label: String
    var bytes: Int64
    var id: String { label }
}

struct ProjectTotal: Identifiable, Equatable {
    var name: String
    var detail: String
    var bytes: Int64
    var safeBytes: Int64
    /// Where most of it is, for the Review button.
    var category: ItemCategory
    var id: String { name }
}

/// How fast free space is shrinking between scans, ignoring clean-ups.
struct Trend: Equatable {
    var bytesPerDay: Double
    var daysUntilFull: Double?
}

/// The Overview's charts and figures, worked out from scan results.
enum Insights {
    static let agentFolders: [(marker: String, name: String)] = [
        ("/.claude/worktrees/", "Claude Code"),
        ("/.cursor/worktrees/", "Cursor"),
        ("/.codex/worktrees/", "Codex"),
    ]
    static let ownName = "Made by you"

    static func creator(of worktree: Item) -> String {
        let path = (worktree.path?.path ?? "") + "/"
        return agentFolders.first { path.contains($0.marker) }?.name ?? ownName
    }

    /// Agents first, largest first; "Made by you" last. Empty groups are left out.
    static func agents(_ worktrees: [Item]) -> [AgentGroup] {
        Dictionary(grouping: worktrees, by: creator).map { name, items in
            let safe = items.filter { $0.isRemovable && $0.risk == .safe }
            return AgentGroup(
                name: name, isAgent: name != ownName, count: items.count,
                bytes: items.reduce(0) { $0 + $1.size }, safeBytes: safe.reduce(0) { $0 + $1.size },
                safeIDs: safe.map(\.id))
        }
        .sorted { ($0.isAgent ? 0 : 1, -$0.bytes, $0.name) < ($1.isAgent ? 0 : 1, -$1.bytes, $1.name) }
    }

    /// Items that aren't inside another item, so nothing is counted twice.
    static func topLevel(_ items: [Item]) -> [Item] {
        var roots = Set<String>()
        var result: [Item] = []
        for item in items.sorted(by: { ($0.path?.path.count ?? 0) < ($1.path?.path.count ?? 0) }) {
            guard let path = item.path?.path else {
                result.append(item)
                continue
            }
            var parent = (path as NSString).deletingLastPathComponent
            var covered = false
            while parent.count > 1, !covered {
                covered = roots.contains(parent)
                parent = (parent as NSString).deletingLastPathComponent
            }
            if !covered {
                roots.insert(path)
                result.append(item)
            }
        }
        return result
    }

    static let ageLabels = ["This week", "This month", "1 to 3 months", "Older"]

    /// Removable space by how long ago it was last touched. Items without a date are left out.
    static func ages(_ items: [Item], now: Date = .now) -> [AgeBucket] {
        var totals = [Int64](repeating: 0, count: ageLabels.count)
        for item in topLevel(items.filter(\.isRemovable)) {
            guard let modified = item.modified else { continue }
            let days = now.timeIntervalSince(modified) / 86_400
            totals[days < 7 ? 0 : days < 30 ? 1 : days < 90 ? 2 : 3] += item.size
        }
        return zip(ageLabels, totals).map { AgeBucket(label: $0, bytes: $1) }
    }

    /// Removable Safe items last touched more than `days` ago.
    static func oldSafeIDs(_ items: [Item], olderThan days: Double = 30, now: Date = .now) -> [String] {
        items.filter { item in
            guard item.isRemovable, item.risk == .safe, let modified = item.modified else { return false }
            return now.timeIntervalSince(modified) > days * 86_400
        }
        .map(\.id)
    }

    /// The projects holding the most removable space, from worktrees and dependency folders.
    static func projects(_ items: [ItemCategory: [Item]], limit: Int = 5) -> [ProjectTotal] {
        let relevant = ((items[.worktrees] ?? []) + (items[.dependencies] ?? []))
            .filter { $0.isRemovable && !$0.subtitle.isEmpty }
        return Dictionary(grouping: topLevel(relevant), by: \.subtitle).map { name, found in
            let worktrees = found.filter { $0.category == .worktrees }
            let folders = found.count - worktrees.count
            var parts: [String] = []
            if !worktrees.isEmpty { parts.append("\(worktrees.count) \(worktrees.count == 1 ? "worktree" : "worktrees")") }
            if folders > 0 { parts.append("\(folders) \(folders == 1 ? "folder" : "folders")") }
            let worktreeBytes = worktrees.reduce(0) { $0 + $1.size }
            let bytes = found.reduce(0) { $0 + $1.size }
            return ProjectTotal(
                name: name, detail: parts.joined(separator: ", "), bytes: bytes,
                safeBytes: found.filter { $0.risk == .safe }.reduce(0) { $0 + $1.size },
                category: worktreeBytes * 2 >= bytes ? .worktrees : .dependencies)
        }
        .sorted { ($0.bytes, $1.name) > ($1.bytes, $0.name) }
        .prefix(limit)
        .map { $0 }
    }

    /// Needs samples at least two days apart. Rises between samples (clean-ups) don't count.
    static func trend(_ samples: [SpaceSample], now: Date = .now) -> Trend? {
        let recent = samples.filter { now.timeIntervalSince($0.date) <= 30 * 86_400 }.sorted { $0.date < $1.date }
        guard let first = recent.first, let last = recent.last else { return nil }
        let days = last.date.timeIntervalSince(first.date) / 86_400
        guard days >= 2 else { return nil }
        var lost: Int64 = 0
        for (earlier, later) in zip(recent, recent.dropFirst()) where later.free < earlier.free {
            lost += earlier.free - later.free
        }
        let perDay = Double(lost) / days
        return Trend(bytesPerDay: perDay, daysUntilFull: perDay > 0 ? Double(last.free) / perDay : nil)
    }
}

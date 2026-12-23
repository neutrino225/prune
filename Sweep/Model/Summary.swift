import Foundation

/// How much of the reclaimable total each category accounts for.
struct CategoryShare: Identifiable, Equatable {
    var category: ItemCategory
    var bytes: Int64
    var fraction: Double
    var id: ItemCategory { category }
}

/// One safe win shown on the Overview.
struct Recommendation: Identifiable, Equatable {
    var category: ItemCategory
    var bytes: Int64
    /// What gets removed and what it costs.
    var detail: String
    var id: ItemCategory { category }
    var title: String { "Free up \(bytes.byteText)" }
}

enum Summary {
    /// Shares add up to the deduplicated total: a folder nested in an earlier
    /// category's item (a worktree's `node_modules`) is counted there only.
    static func shares(of items: [ItemCategory: [Item]]) -> [CategoryShare] {
        var counted: [Item] = []
        var previous: Int64 = 0
        var result: [(ItemCategory, Int64)] = []
        for category in ItemCategory.allCases {
            counted += (items[category] ?? []).filter(\.isRemovable)
            let total = counted.dedupedSize
            if total > previous { result.append((category, total - previous)) }
            previous = total
        }
        return result.map { category, bytes in
            CategoryShare(category: category, bytes: bytes,
                          fraction: Double(bytes) / Double(max(previous, 1)))
        }
    }

    /// Smaller wins than this aren't worth a card.
    static let minimumWin: Int64 = 100_000_000

    /// The largest groups of Safe items, at most `limit`.
    static func recommendations(
        from items: [ItemCategory: [Item]], limit: Int = 3, minimum: Int64 = minimumWin
    ) -> [Recommendation] {
        ItemCategory.allCases.compactMap { category -> Recommendation? in
            let safe = (items[category] ?? []).filter { $0.isRemovable && $0.risk == .safe }
            let bytes = safe.dedupedSize
            guard bytes > 0, bytes >= minimum else { return nil }
            return Recommendation(category: category, bytes: bytes, detail: detail(for: category, safe))
        }
        .sorted { $0.bytes > $1.bytes }
        .prefix(limit)
        .map { $0 }
    }

    private static func detail(for category: ItemCategory, _ items: [Item]) -> String {
        let count = items.count
        func plural(_ noun: String, _ many: String? = nil) -> String {
            "\(count) \(count == 1 ? noun : many ?? noun + "s")"
        }
        return switch category {
        case .worktrees:
            "Remove \(plural(items.allSatisfy { $0.status == "Merged" } ? "merged worktree" : "finished worktree")). Your branches stay."
        case .docker: "Remove \(plural("unused Docker item")). Docker rebuilds what it needs."
        case .dependencies:
            "Clear \(plural("dependency folder")) from older projects. You’ll reinstall when you return."
        case .packageCaches: "Clear \(plural("package cache")). Your tools download them again."
        case .xcode: "Clear \(plural("Xcode cache")). Your next build takes longer."
        case .appCaches: "Clear \(plural("app cache")). Apps rebuild them."
        case .largeFolders: "Look through \(plural("folder"))."
        }
    }
}

import Foundation

/// What the cleaner does to remove an item.
enum CleanAction: Sendable, Hashable, Codable {
    /// Remove everything inside a folder, keeping the folder.
    case deleteContents(URL)
    /// Remove a file or folder.
    case delete(URL)
    /// Run a tool's own cleanup command.
    case command(tool: String, arguments: [String])
    /// `git worktree remove`; `--force` is added only for confirmed Has-work items.
    case worktreeRemove(repository: URL, path: URL)

    func preview(forced: Bool) -> String {
        switch self {
        case .deleteContents(let url): "Delete the contents of \(url.path)"
        case .delete(let url): "Delete \(url.path)"
        case .command(let tool, let arguments): ([tool] + arguments).joined(separator: " ")
        case .worktreeRemove(let repository, let path):
            "git -C \(repository.path) worktree remove \(forced ? "--force " : "")\(path.path)"
        }
    }
}

/// One row in a category table. Produced only by scanners.
struct Item: Identifiable, Sendable, Hashable, Codable {
    let id: String
    let category: ItemCategory
    var title: String
    var subtitle: String
    var path: URL?
    var size: Int64
    var modified: Date?
    var risk: Risk
    /// Short status word shown beside the risk symbol, e.g. "Merged".
    var status: String
    var reason: String
    /// What removing it costs.
    var cost: String
    /// `nil` means the item is read-only.
    var action: CleanAction?
    /// Moved to the Trash even when the user deletes outright (cannot be regenerated).
    var alwaysTrash: Bool = false
    /// Cleaning order; lower runs first (containers before the images they use).
    var order: Int = 0

    var isRemovable: Bool { action != nil }

    // Non-optional sort keys for `Table`.
    var sortDate: Date { modified ?? .distantPast }
    var sortStatus: Int { isRemovable ? risk.rawValue : Risk.hasWork.rawValue + 1 }

    var ageText: String {
        guard let modified else { return "—" }
        let days = Calendar.current.dateComponents([.day], from: modified, to: .now).day ?? 0
        switch max(days, 0) {
        case 0: return "Today"
        case 1: return "Yesterday"
        case 2..<60: return "\(days) days"
        case 60..<730: return "\(days / 30) months"
        default: return "\(days / 365) years"
        }
    }
}

extension Int64 {
    var byteText: String { formatted(.byteCount(style: .file)) }
}

extension Sequence where Element == Item {
    /// Total size, counting a folder once when items are nested
    /// (a worktree's `node_modules` is also part of the worktree).
    var dedupedSize: Int64 {
        var total: Int64 = 0
        var roots = Set<String>()
        let sorted = self.sorted { ($0.path?.path.count ?? 0) < ($1.path?.path.count ?? 0) }
        for item in sorted {
            guard let path = item.path?.path else {
                total += item.size
                continue
            }
            var parent = (path as NSString).deletingLastPathComponent
            var covered = false
            while parent.count > 1 {
                if roots.contains(parent) {
                    covered = true
                    break
                }
                parent = (parent as NSString).deletingLastPathComponent
            }
            if !covered {
                total += item.size
                roots.insert(path)
            }
        }
        return total
    }
}

import Foundation

/// Read-only: big folders in the home folder that no other category owns.
struct LargeFolderScanner: ItemScanner {
    let category = ItemCategory.largeFolders
    private static let minimumSize: Int64 = 100_000_000

    /// Owned by other categories, or privacy-protected (reading them raises system prompts).
    static let excluded: Set<String> = [
        "Library", "Documents", "Desktop", "Downloads", "Pictures", "Movies", "Music",
        ".Trash", ".cache", ".npm", ".gradle",
    ]

    func scan(_ context: ScanContext) async throws -> ScanResult {
        let roots = Set(context.scanRoots.map(SafetyPolicy.canonical))
        let folders = FileProbe.subdirectories(of: context.home).filter {
            !Self.excluded.contains($0.lastPathComponent) && !roots.contains(SafetyPolicy.canonical($0))
        }
        let usage = try await DiskSizer.measureAll(folders)
        let items = folders.compactMap { url -> Item? in
            guard let size = usage[url]?.bytes, size >= Self.minimumSize else { return nil }
            return Item(
                id: "large:\(url.path)", category: category, title: url.lastPathComponent,
                subtitle: context.abbreviate(url), path: url, size: size, modified: usage[url]?.newest,
                risk: .review, status: "View only",
                reason: "Prune can’t tell what’s safe to remove here, so it leaves this folder alone.",
                cost: "Open it in Finder and decide what you still need.", action: nil)
        }
        return ScanResult(
            items: Array(items.sorted { $0.size > $1.size }.prefix(25)),
            note: "Your documents, downloads and media stay unread")
    }
}

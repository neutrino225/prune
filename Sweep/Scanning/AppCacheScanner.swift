import Foundation

struct AppCacheScanner: ItemScanner {
    let category = ItemCategory.appCaches
    private static let minimumSize: Int64 = 1_000_000

    static func isListed(_ name: String) -> Bool {
        !name.hasPrefix("com.apple.") && name != "CloudKit" && name != "local.sweep.app"
    }

    func scan(_ context: ScanContext) async throws -> ScanResult {
        var folders: [(url: URL, kind: String)] = []
        for (path, kind) in [("Library/Caches", "Caches"), ("Library/Logs", "Logs")] {
            for url in FileProbe.subdirectories(of: context.home.appendingPathComponent(path)) {
                let name = url.lastPathComponent
                guard Self.isListed(name) else { continue }
                if kind == "Caches", PackageCacheScanner.ownedLibraryCaches.contains(name) { continue }
                folders.append((url, kind))
            }
        }
        let usage = try await DiskSizer.measureAll(folders.map(\.url))
        let items = folders.compactMap { url, kind -> Item? in
            guard let size = usage[url]?.bytes, size >= Self.minimumSize else { return nil }
            var action: CleanAction? = .deleteContents(url)
            if (try? context.policy.validate(url)) == nil { action = nil }
            return Item(
                id: "app:\(url.path)", category: category, title: url.lastPathComponent, subtitle: kind,
                path: url, size: size, modified: usage[url]?.newest, risk: .review, status: "Check first",
                reason: kind == "Logs" ? "A record of what this app has been doing." : "Temporary files this app keeps. Quit it before you remove them.",
                cost: kind == "Logs" ? "You can’t get old logs back." : "The app rebuilds them and may open more slowly once.",
                action: action)
        }
        return ScanResult(items: items.sorted { $0.size > $1.size })
    }
}

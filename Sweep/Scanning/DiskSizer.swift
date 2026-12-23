import Foundation

struct DiskUsage: Sendable, Equatable {
    var bytes: Int64 = 0
    /// Newest modification date, ignoring `.git` and `node_modules`.
    var newest: Date?
}

/// Allocated size on disk. Never follows symlinks; hard links count once per walk.
enum DiskSizer {
    private static let keys: [URLResourceKey] = [
        .totalFileAllocatedSizeKey, .isRegularFileKey, .isDirectoryKey, .isSymbolicLinkKey,
        .contentModificationDateKey, .linkCountKey, .fileResourceIdentifierKey,
    ]

    static func measure(_ url: URL, ignoringDatesIn ignored: Set<String> = [".git", "node_modules"]) throws -> DiskUsage {
        var usage = DiskUsage()
        guard let root = try? url.resourceValues(forKeys: Set(keys)) else { return usage }
        if root.isDirectory != true || root.isSymbolicLink == true {
            usage.bytes = Int64(root.totalFileAllocatedSize ?? 0)
            usage.newest = root.contentModificationDate
            return usage
        }
        usage.newest = root.contentModificationDate
        guard let enumerator = FileManager.default.enumerator(
            at: url, includingPropertiesForKeys: keys, options: [], errorHandler: { _, _ in true })
        else { return usage }

        var seenLinks = Set<AnyHashable>()
        var visited = 0
        var ignoredLevel: Int?
        while let entry = enumerator.nextObject() as? URL {
            visited += 1
            if visited % 512 == 0 { try Task.checkCancellation() }
            if let level = ignoredLevel, enumerator.level <= level { ignoredLevel = nil }
            if ignoredLevel == nil, ignored.contains(entry.lastPathComponent) { ignoredLevel = enumerator.level }

            guard let values = try? entry.resourceValues(forKeys: Set(keys)) else { continue }
            if ignoredLevel == nil, let date = values.contentModificationDate, date > (usage.newest ?? .distantPast) {
                usage.newest = date
            }
            if values.isRegularFile == true, (values.linkCount ?? 1) > 1,
               let identifier = values.fileResourceIdentifier as? NSObject,
               !seenLinks.insert(AnyHashable(identifier)).inserted {
                continue
            }
            usage.bytes += Int64(values.totalFileAllocatedSize ?? 0)
        }
        try Task.checkCancellation()
        return usage
    }

    /// Measures several folders, a few at a time.
    static func measureAll(_ urls: [URL], width: Int = 4) async throws -> [URL: DiskUsage] {
        try await withThrowingTaskGroup(of: (URL, DiskUsage).self) { group in
            var pending = urls.makeIterator()
            var results: [URL: DiskUsage] = [:]
            func addNext() {
                guard let url = pending.next() else { return }
                group.addTask { (url, try measure(url)) }
            }
            for _ in 0..<width { addNext() }
            while let (url, usage) = try await group.next() {
                results[url] = usage
                addNext()
            }
            return results
        }
    }
}

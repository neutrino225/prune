import Foundation

struct DiskUsage: Sendable, Equatable {
    var bytes: Int64 = 0
    /// Newest modification date, ignoring `.git` and `node_modules`.
    var newest: Date?
}

/// Allocated size on disk. Never follows symlinks; hard links count once per walk.
enum DiskSizer {
    private struct FileID: Hashable {
        var device: Int32
        var inode: UInt64
    }

    static func measure(_ url: URL, ignoringDatesIn ignored: Set<String> = [".git", "node_modules"]) throws -> DiskUsage {
        var usage = DiskUsage()
        var root = stat()
        guard lstat(url.path, &root) == 0 else { return usage }
        usage.newest = Date(timeIntervalSince1970: Double(root.st_mtimespec.tv_sec))
        guard (root.st_mode & S_IFMT) == S_IFDIR else {
            usage.bytes = Int64(root.st_blocks) * 512
            return usage
        }

        let ignoredNames = FileWalk.Names(ignored)
        var seenLinks = Set<FileID>()
        var ignoredLevel: Int?
        var bytes: Int64 = 0
        var newest = usage.newest ?? .distantPast
        try FileWalk.walk(url) { entry in
            if let level = ignoredLevel, entry.level <= level { ignoredLevel = nil }
            if ignoredLevel == nil, entry.isNamed(in: ignoredNames) { ignoredLevel = entry.level }
            if ignoredLevel == nil, entry.modified > newest { newest = entry.modified }

            if entry.isRegularFile, entry.status.st_nlink > 1,
               !seenLinks.insert(FileID(device: entry.status.st_dev, inode: entry.status.st_ino)).inserted {
                return .descend
            }
            bytes += entry.allocatedBytes
            return .descend
        }
        usage.bytes = bytes
        usage.newest = newest
        return usage
    }

    /// Measures several folders, a few at a time.
    static func measureAll(_ urls: [URL], width: Int = 8) async throws -> [URL: DiskUsage] {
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

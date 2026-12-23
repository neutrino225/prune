import Foundation

/// A fast, read-only walk of a folder tree using `fts`, which hands back each
/// entry's `stat` as it goes. It never follows symlinks.
enum FileWalk {
    /// File names to compare against without building a `String` per entry.
    struct Names: Sendable {
        private let names: [ContiguousArray<CChar>]

        init(_ names: some Sequence<String>) {
            self.names = names.map { $0.utf8CString }
        }

        fileprivate func contains(_ name: UnsafePointer<CChar>) -> Bool {
            names.contains { candidate in
                candidate.withUnsafeBufferPointer { strcmp(name, $0.baseAddress!) == 0 }
            }
        }
    }

    struct Entry {
        fileprivate let name: UnsafePointer<CChar>
        /// Depth below the root, starting at 1 for its children.
        let level: Int
        let status: stat

        var isDirectory: Bool { (status.st_mode & S_IFMT) == S_IFDIR }
        var isRegularFile: Bool { (status.st_mode & S_IFMT) == S_IFREG }
        var allocatedBytes: Int64 { Int64(status.st_blocks) * 512 }
        var modified: Date {
            Date(timeIntervalSince1970: Double(status.st_mtimespec.tv_sec) + Double(status.st_mtimespec.tv_nsec) / 1e9)
        }

        func isNamed(in names: Names) -> Bool { names.contains(name) }
    }

    enum Step { case descend, skipDescendants }

    /// Calls `visit` for everything below `url`, parents before children.
    /// Unreadable entries are skipped. Throws `CancellationError` when cancelled.
    static func walk(_ url: URL, _ visit: (Entry) -> Step) throws {
        guard let path = strdup(url.path) else { return }
        defer { free(path) }
        var paths: [UnsafeMutablePointer<CChar>?] = [path, nil]
        guard let tree = fts_open(&paths, FTS_PHYSICAL | FTS_NOCHDIR, nil) else { return }
        defer { fts_close(tree) }

        var visited = 0
        while let node = fts_read(tree) {
            visited += 1
            if visited % 1024 == 0 { try Task.checkCancellation() }
            let kind = Int32(node.pointee.fts_info)
            guard node.pointee.fts_level > 0,
                  kind == FTS_D || kind == FTS_F || kind == FTS_SL || kind == FTS_SLNONE || kind == FTS_DEFAULT,
                  let status = node.pointee.fts_statp
            else { continue }
            let step = withUnsafePointer(to: &node.pointee.fts_name) { pointer in
                pointer.withMemoryRebound(to: CChar.self, capacity: Int(node.pointee.fts_namelen) + 1) { name in
                    visit(Entry(name: name, level: Int(node.pointee.fts_level), status: status.pointee))
                }
            }
            if step == .skipDescendants, kind == FTS_D { fts_set(tree, node, FTS_SKIP) }
        }
        try Task.checkCancellation()
    }
}

/// Runs `body` over `items`, at most `width` at a time, keeping their order.
func concurrentMap<Input: Sendable, Output: Sendable>(
    _ items: [Input], width: Int, _ body: @escaping @Sendable (Input) async throws -> Output
) async throws -> [Output] {
    try await withThrowingTaskGroup(of: (Int, Output).self) { group in
        var results = [Output?](repeating: nil, count: items.count)
        var next = 0
        func addNext() {
            guard next < items.count else { return }
            let index = next
            next += 1
            group.addTask { (index, try await body(items[index])) }
        }
        for _ in 0..<max(width, 1) { addNext() }
        while let (index, output) = try await group.next() {
            results[index] = output
            addNext()
        }
        return results.compactMap { $0 }
    }
}

import Foundation

/// `node_modules` and build output inside the scan roots.
struct DependencyScanner: ItemScanner {
    let category = ItemCategory.dependencies

    private static let artifacts: [String: String] = [
        "node_modules": "You’ll need to reinstall packages next time you open this project.",
        ".next": "Your next Next.js build takes longer while it rebuilds.",
        ".turbo": "Your next Turborepo run takes longer.",
        "dist": "You’ll need to build this project again.",
        "build": "You’ll need to build this project again.",
        "target": "Your next cargo build compiles everything again.",
        ".venv": "You’ll need to reinstall the Python requirements.",
        "Pods": "You’ll need to run pod install again.",
        "DerivedData": "Your next Xcode build starts from scratch.",
    ]

    func scan(_ context: ScanContext) async throws -> ScanResult {
        var found: [(url: URL, root: URL)] = []
        for root in context.scanRoots where FileProbe.isRealDirectory(root) {
            try Self.walk(root, depth: 10) { found.append(($0, root)) }
        }

        var candidates: [(url: URL, root: URL)] = []
        for candidate in found {
            try Task.checkCancellation()
            if try await qualifies(candidate.url, context) { candidates.append(candidate) }
        }

        let usage = try await DiskSizer.measureAll(candidates.map(\.url))
        var touched: [URL: Date?] = [:]
        var items: [Item] = []
        for (url, root) in candidates {
            guard let size = usage[url]?.bytes, size > 0 else { continue }
            let project = Self.project(of: url, root: root)
            if touched[project] == nil {
                touched[project] = .some(try Self.lastTouched(project))
            }
            let modified = touched[project] ?? nil
            let stale = context.isStale(modified)
            var action: CleanAction? = .delete(url)
            if (try? context.policy.validate(url)) == nil { action = nil }

            items.append(Item(
                id: "dependency:\(url.path)", category: category,
                title: String(url.path.dropFirst(project.path.count).drop { $0 == "/" }),
                subtitle: project.lastPathComponent, path: url, size: size, modified: modified,
                risk: stale ? .safe : .review, status: stale ? "Not used lately" : "Recently used",
                reason: stale
                    ? "You haven’t changed this project in over \(context.staleDays) days."
                    : "You changed this project in the last \(context.staleDays) days.",
                cost: Self.artifacts[url.lastPathComponent] ?? "You’ll need to build this project again.",
                action: action))
        }
        return ScanResult(items: items)
    }

    static func walk(_ directory: URL, depth: Int, found: (URL) -> Void) throws {
        try Task.checkCancellation()
        guard depth > 0 else { return }
        for child in FileProbe.subdirectories(of: directory) {
            let name = child.lastPathComponent
            if name == ".git" || name == "Library" { continue }
            if name == "target" {
                if FileProbe.exists(directory.appendingPathComponent("Cargo.toml")) {
                    found(child)
                    continue
                }
            } else if artifacts[name] != nil {
                found(child)
                continue
            }
            try walk(child, depth: depth - 1, found: found)
        }
    }

    /// Folders with tracked files are source, not output; `dist` and `build` must also be git-ignored.
    private func qualifies(_ url: URL, _ context: ScanContext) async throws -> Bool {
        let parent = url.deletingLastPathComponent()
        let name = url.lastPathComponent
        let needsIgnore = name == "dist" || name == "build"
        guard await context.shell.isAvailable("git") else { return !needsIgnore }
        let inside = try await context.shell.run("git", ["-C", parent.path, "rev-parse", "--is-inside-work-tree"])
        guard inside.succeeded else { return !needsIgnore }
        let tracked = try await context.shell.run("git", ["-C", parent.path, "ls-files", "--", name])
        guard tracked.succeeded, tracked.stdout.isEmpty else { return false }
        guard needsIgnore else { return true }
        return try await context.shell.run("git", ["-C", parent.path, "check-ignore", "-q", "--", name]).succeeded
    }

    /// The nearest enclosing checkout, else the first folder below the scan root.
    static func project(of url: URL, root: URL) -> URL {
        var current = url.deletingLastPathComponent()
        while current.path.count > root.path.count {
            if FileProbe.exists(current.appendingPathComponent(".git")) { return current }
            current = current.deletingLastPathComponent()
        }
        let relative = url.path.dropFirst(root.path.count).split(separator: "/")
        return relative.count > 1 ? root.appendingPathComponent(String(relative[0])) : root
    }

    /// Newest change to any file that is not itself an artifact.
    static func lastTouched(_ project: URL) throws -> Date? {
        var newest: Date?
        var visited = 0
        let keys: [URLResourceKey] = [.contentModificationDateKey, .isDirectoryKey]
        guard let enumerator = FileManager.default.enumerator(
            at: project, includingPropertiesForKeys: keys, options: [], errorHandler: { _, _ in true })
        else { return nil }
        while let entry = enumerator.nextObject() as? URL {
            visited += 1
            if visited % 512 == 0 { try Task.checkCancellation() }
            let name = entry.lastPathComponent
            if name == ".git" || name == ".DS_Store" || artifacts[name] != nil {
                enumerator.skipDescendants()
                continue
            }
            let values = try? entry.resourceValues(forKeys: Set(keys))
            // Folder dates change when artifacts are removed, so only files count.
            if values?.isDirectory == false, let date = values?.contentModificationDate,
               date > (newest ?? .distantPast) {
                newest = date
            }
        }
        return newest
    }
}

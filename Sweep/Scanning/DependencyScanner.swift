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
        // Look inside each top-level project at the same time.
        var found: [(url: URL, root: URL)] = []
        for root in context.scanRoots where FileProbe.isRealDirectory(root) {
            var projects: [URL] = []
            try Self.walk(root, depth: 1, found: { found.append(($0, root)) }, tooDeep: { projects.append($0) })
            let nested = try await concurrentMap(projects, width: 8) { project -> [URL] in
                var urls: [URL] = []
                try Self.walk(project, depth: 9) { urls.append($0) }
                return urls
            }
            found += nested.flatMap { $0 }.map { ($0, root) }
        }

        // Each check is a couple of git calls, so run several at once.
        let urls = found.map(\.url)
        let passes = try await concurrentMap(urls, width: 8) { try await qualifies($0, context) }
        let candidates = zip(found, passes).filter(\.1).map(\.0)

        let usage = try await DiskSizer.measureAll(candidates.map(\.url))
        let sized = candidates.filter { (usage[$0.url]?.bytes ?? 0) > 0 }
        var projects: [URL] = []
        for candidate in sized {
            let project = Self.project(of: candidate.url, root: candidate.root)
            if !projects.contains(project) { projects.append(project) }
        }
        let dates = try await concurrentMap(projects, width: 6) { try Self.lastTouched($0) }
        let touched = Dictionary(uniqueKeysWithValues: zip(projects, dates))

        var items: [Item] = []
        for (url, root) in sized {
            guard let size = usage[url]?.bytes else { continue }
            let project = Self.project(of: url, root: root)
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

    /// `tooDeep` receives the folders left unexplored when `depth` runs out.
    static func walk(
        _ directory: URL, depth: Int, found: (URL) -> Void, tooDeep: (URL) -> Void = { _ in }
    ) throws {
        try Task.checkCancellation()
        guard depth > 0 else {
            tooDeep(directory)
            return
        }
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
            try walk(child, depth: depth - 1, found: found, tooDeep: tooDeep)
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

    private static let skippedNames = FileWalk.Names([".git", ".DS_Store"] + artifacts.keys)

    /// Newest change to any file that is not itself an artifact.
    static func lastTouched(_ project: URL) throws -> Date? {
        var newest: Date?
        try FileWalk.walk(project) { entry in
            if entry.isNamed(in: skippedNames) { return .skipDescendants }
            // Folder dates change when artifacts are removed, so only files count.
            if !entry.isDirectory, entry.modified > (newest ?? .distantPast) { newest = entry.modified }
            return .descend
        }
        return newest
    }
}

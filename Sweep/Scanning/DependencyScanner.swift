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

        let qualified = try await qualifying(found.map(\.url), context)
        let candidates = found.filter { qualified.contains($0.url) }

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
    /// Git is asked once per checkout about all of its folders, not once per folder.
    private func qualifying(_ urls: [URL], _ context: ScanContext) async throws -> Set<URL> {
        @Sendable func needsIgnore(_ url: URL) -> Bool { ["dist", "build"].contains(url.lastPathComponent) }
        let outsideGit = Set(urls.filter { !needsIgnore($0) })
        guard await context.shell.isAvailable("git") else { return outsideGit }

        var groups: [URL: [URL]] = [:]
        var result = Set<URL>()
        for url in urls {
            if let checkout = Self.checkout(containing: url) {
                groups[checkout, default: []].append(url)
            } else if !needsIgnore(url) {
                result.insert(url)
            }
        }

        let checked = try await concurrentMap(Array(groups), width: 8) { checkout, folders -> [URL] in
            @Sendable func relative(_ url: URL) -> String { String(url.path.dropFirst(checkout.path.count + 1)) }
            let git = ["--literal-pathspecs", "-C", checkout.path]
            let tracked = try await context.shell.run("git", git + ["ls-files", "-z", "--"] + folders.map(relative))
            guard tracked.succeeded else {
                // Not a working checkout after all: treat its folders as outside git.
                let inside = try await context.shell.run("git", ["-C", checkout.path, "rev-parse", "--is-inside-work-tree"])
                return inside.succeeded ? [] : folders.filter { !needsIgnore($0) }
            }
            let files = tracked.stdout.split(separator: "\0").map(String.init)
            let untracked = folders.filter { folder in
                let prefix = relative(folder) + "/"
                return !files.contains { $0.hasPrefix(prefix) }
            }
            let unsure = untracked.filter(needsIgnore)
            guard !unsure.isEmpty else { return untracked }
            let ignored = try await context.shell.run(
                "git", ["-c", "core.quotePath=false", "-C", checkout.path, "check-ignore", "--"] + unsure.map(relative))
            // A name git has to quote won't match here, which only means Sweep leaves it alone.
            let ignoredPaths = Set(ignored.stdout.split(separator: "\n").map(String.init))
            return untracked.filter { !needsIgnore($0) || ignoredPaths.contains(relative($0)) }
        }
        return result.union(checked.flatMap { $0 })
    }

    /// The nearest folder above `url` that holds a `.git`.
    private static func checkout(containing url: URL) -> URL? {
        var current = url.deletingLastPathComponent()
        while current.path != "/" {
            if FileProbe.exists(current.appendingPathComponent(".git")) { return current }
            current = current.deletingLastPathComponent()
        }
        return nil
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

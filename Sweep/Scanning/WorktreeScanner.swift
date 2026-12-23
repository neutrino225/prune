import Foundation

struct WorktreeScanner: ItemScanner {
    let category = ItemCategory.worktrees
    /// Folders where coding tools keep their own worktrees.
    static let toolFolders = [".cursor/worktrees", ".codex/worktrees"]
    static let repositoryFolders = [".claude/worktrees", ".worktrees"]

    func scan(_ context: ScanContext) async throws -> ScanResult {
        guard await context.shell.isAvailable("git") else {
            throw ScanUnavailable(kind: .toolMissing, message: "Install Git to see your worktrees.")
        }
        var repositories: [String: URL] = [:]
        for root in context.scanRoots {
            for repository in Self.findRepositories(under: root, depth: 3) {
                repositories[SafetyPolicy.canonical(repository)] = repository
            }
        }

        var orphans: [URL] = []
        for folder in Self.toolFolders {
            let base = context.home.appendingPathComponent(folder, isDirectory: true)
            for child in FileProbe.subdirectories(of: base) {
                let linked = Self.findLinkedWorktrees(in: child, depth: 2)
                if linked.isEmpty { orphans.append(child) }
                for worktree in linked {
                    if let repository = try await mainRepository(of: worktree, context) {
                        repositories[SafetyPolicy.canonical(repository)] = repository
                    } else {
                        orphans.append(worktree)
                    }
                }
            }
        }

        // Ask every repository for its worktrees at once, then check the worktrees
        // themselves a few at a time: each one costs several git calls and a size walk.
        struct Job: Sendable {
            var repository: URL
            var entry: WorktreeEntry
            var defaults: [String]
        }
        struct Listing: Sendable {
            var jobs: [Job] = []
            var registered: [String] = []
            var orphans: [URL] = []
        }
        let ordered = repositories.sorted { $0.key < $1.key }.map(\.value)
        let listings = try await concurrentMap(ordered, width: 8) { repository -> Listing in
            var result = Listing()
            let listing = try await git(repository, ["worktree", "list", "--porcelain"], context)
            guard listing.succeeded else { return result }
            let entries = WorktreeParser.parse(listing.stdout)
            let linked = entries.dropFirst().filter { !$0.isBare }
            result.registered = entries.map { SafetyPolicy.canonical(URL(fileURLWithPath: $0.path)) }
            if !linked.isEmpty {
                let defaults = try await defaultBranches(of: repository, context)
                result.jobs = linked.map { Job(repository: repository, entry: $0, defaults: defaults) }
            }
            for folder in Self.repositoryFolders {
                result.orphans += FileProbe.subdirectories(of: repository.appendingPathComponent(folder))
            }
            return result
        }

        let registered = Set(listings.flatMap(\.registered))
        orphans += listings.flatMap(\.orphans)
        var items = try await concurrentMap(listings.flatMap(\.jobs), width: 6) { job in
            try await item(for: job.entry, in: job.repository, defaults: job.defaults, context)
        }

        let unregistered = orphans.filter { !Self.isRegistered($0, registered) }
        let usage = try await DiskSizer.measureAll(unregistered, width: 6)
        for orphan in unregistered {
            guard let usage = usage[orphan], usage.bytes > 0 else { continue }
            items.append(orphanItem(orphan, usage: usage, context))
        }
        return ScanResult(items: items)
    }

    /// True when the folder is a registered worktree or contains one.
    private static func isRegistered(_ url: URL, _ registered: Set<String>) -> Bool {
        let path = SafetyPolicy.canonical(url)
        return registered.contains(path) || registered.contains { $0.hasPrefix(path + "/") }
    }

    static func findRepositories(under url: URL, depth: Int) -> [URL] {
        if FileProbe.isRealDirectory(url.appendingPathComponent(".git")) { return [url] }
        guard depth > 0 else { return [] }
        return FileProbe.subdirectories(of: url)
            .filter { !["node_modules", "Library"].contains($0.lastPathComponent) }
            .flatMap { findRepositories(under: $0, depth: depth - 1) }
    }

    private static func findLinkedWorktrees(in url: URL, depth: Int) -> [URL] {
        let marker = url.appendingPathComponent(".git")
        if FileProbe.exists(marker) { return FileProbe.isRealDirectory(marker) ? [] : [url] }
        guard depth > 0 else { return [] }
        return FileProbe.subdirectories(of: url).flatMap { findLinkedWorktrees(in: $0, depth: depth - 1) }
    }

    private func git(_ directory: URL, _ arguments: [String], _ context: ScanContext) async throws -> CommandResult {
        try await context.shell.run("git", ["-C", directory.path] + arguments)
    }

    private func mainRepository(of worktree: URL, _ context: ScanContext) async throws -> URL? {
        let result = try await git(worktree, ["rev-parse", "--path-format=absolute", "--git-common-dir"], context)
        guard result.succeeded else { return nil }
        let common = URL(fileURLWithPath: result.stdout.trimmingCharacters(in: .whitespacesAndNewlines))
        return common.lastPathComponent == ".git" ? common.deletingLastPathComponent() : common
    }

    /// The remote's default branch plus local `main` / `master`, whichever exist.
    private func defaultBranches(of repository: URL, _ context: ScanContext) async throws -> [String] {
        var candidates = ["refs/heads/main", "refs/heads/master"]
        let remote = try await git(repository, ["symbolic-ref", "--quiet", "refs/remotes/origin/HEAD"], context)
        if remote.succeeded {
            candidates.insert(remote.stdout.trimmingCharacters(in: .whitespacesAndNewlines), at: 0)
        }
        var found: [String] = []
        for candidate in candidates {
            let check = try await git(repository, ["rev-parse", "--verify", "--quiet", candidate], context)
            if check.succeeded { found.append(candidate) }
        }
        return found
    }

    private func item(
        for entry: WorktreeEntry, in repository: URL, defaults: [String], _ context: ScanContext
    ) async throws -> Item {
        let path = URL(fileURLWithPath: entry.path, isDirectory: true)
        var facts = WorktreeFacts()
        facts.folderMissing = !FileProbe.exists(path)
        var usage = DiskUsage()

        if facts.folderMissing {
            // A branch keeps its commits; only a detached HEAD can lose them.
            if entry.isDetached, let head = entry.head {
                facts.unpushed = try await count(repository, [head, "--not", "--branches", "--remotes"], context) ?? 1
            }
        } else {
            // The size walk and the git checks don't depend on each other, so they overlap.
            async let measured = Self.measure(path)
            async let pendingStatus = git(path, ["status", "--porcelain"], context)
            async let unpushed = count(path, ["HEAD", "--not", "--remotes"], context)
            async let secrets = hasLocalSecrets(path, repository: repository, context)
            let status = try await pendingStatus
            if status.succeeded, let head = entry.head {
                facts.uncommitted = status.stdout.split(separator: "\n").count
                for branch in defaults where !facts.mergedIntoDefault {
                    // The worktree's own branch is trivially "merged" into itself.
                    if let name = entry.branch, branch == "refs/heads/\(name)" { continue }
                    facts.mergedIntoDefault = try await git(
                        repository, ["merge-base", "--is-ancestor", head, branch], context).succeeded
                }
                facts.unpushed = try await unpushed ?? 1
                facts.hasLocalSecrets = try await secrets
            } else {
                facts.checkFailed = true
                _ = try await (unpushed, secrets)
            }
            usage = try await measured
            facts.isStale = context.isStale(usage.newest)
            facts.touchedToday = usage.newest.map { context.now.timeIntervalSince($0) < 86_400 } ?? false
        }

        var (risk, status, reason) = facts.verdict
        var action: CleanAction? = .worktreeRemove(repository: repository, path: path)
        if let lock = entry.lockedReason {
            action = nil
            status = "Locked"
            reason = lock.isEmpty ? "This worktree is locked, so Sweep leaves it alone." : "Locked: \(lock)"
        } else {
            do {
                try context.policy.validate(path)
            } catch {
                action = nil
                reason = error.localizedDescription
            }
        }

        return Item(
            id: "worktree:\(entry.path)", category: category,
            title: entry.branch ?? path.lastPathComponent,
            subtitle: repository.lastPathComponent, path: path, size: usage.bytes,
            modified: usage.newest, risk: risk, status: status, reason: reason,
            cost: "Your branches and commits stay in the repository. The folder goes, along with "
                + "ignored files such as installed packages.",
            action: action, order: 10)
    }

    private static func measure(_ url: URL) async throws -> DiskUsage {
        try DiskSizer.measure(url)
    }

    private func count(_ directory: URL, _ range: [String], _ context: ScanContext) async throws -> Int? {
        let result = try await git(directory, ["rev-list", "--count"] + range, context)
        return result.succeeded ? Int(result.stdout.trimmingCharacters(in: .whitespacesAndNewlines)) : nil
    }

    /// Ignored `.env*` files are invisible to `git status` but are lost with the worktree.
    private func hasLocalSecrets(_ worktree: URL, repository: URL, _ context: ScanContext) async throws -> Bool {
        let result = try await git(
            worktree, ["ls-files", "-z", "--others", "--ignored", "--exclude-standard", "--directory"], context)
        return result.stdout.split(separator: "\0").contains { entry in
            let relative = String(entry)
            guard (relative as NSString).lastPathComponent.hasPrefix(".env"), !relative.hasSuffix("/")
            else { return false }
            return !FileManager.default.contentsEqual(
                atPath: worktree.appendingPathComponent(relative).path,
                andPath: repository.appendingPathComponent(relative).path)
        }
    }

    private func orphanItem(_ url: URL, usage: DiskUsage, _ context: ScanContext) -> Item {
        var action: CleanAction? = .delete(url)
        var reason = "Git no longer tracks this folder, so Sweep can’t check what’s inside."
        do {
            try context.policy.validate(url)
        } catch {
            action = nil
            reason = error.localizedDescription
        }
        return Item(
            id: "worktree:\(url.path)", category: category, title: url.lastPathComponent,
            subtitle: context.abbreviate(url.deletingLastPathComponent()), path: url,
            size: usage.bytes, modified: usage.newest, risk: .hasWork, status: "Not linked",
            reason: reason, cost: "Git can’t bring this folder back, so look inside before you remove it.",
            action: action, order: 10)
    }
}

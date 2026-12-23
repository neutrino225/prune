import Foundation

struct CleanOutcome: Identifiable, Sendable {
    var item: Item
    var freed: Int64
    var trashed: Bool
    /// `nil` on success; otherwise the tool's or system's own message.
    var error: String?

    var id: String { item.id }
    var succeeded: Bool { error == nil }
}

struct CleanOptions: Sendable {
    var moveToTrash = false
    /// Has-work items the user explicitly confirmed.
    var confirmedHasWork: Set<String> = []
}

private enum CleanError: LocalizedError {
    case unknownItem, readOnly, notConfirmed
    case tool(String)

    var errorDescription: String? {
        switch self {
        case .unknownItem: "This list is out of date. Scan again, then try once more."
        case .readOnly: "Prune can show this item but doesn’t remove it."
        case .notConfirmed: "This holds your work, so Prune kept it."
        case .tool(let message): message
        }
    }
}

/// Removes items. Callers pass item IDs, never paths: only what a scanner
/// registered in this session can be deleted.
actor Cleaner {
    private var registry: [String: Item] = [:]
    private var policy: SafetyPolicy
    private let shell: any CommandRunning
    private let trash: @Sendable (URL) throws -> Void

    init(
        policy: SafetyPolicy, shell: any CommandRunning,
        trash: @escaping @Sendable (URL) throws -> Void = {
            try FileManager.default.trashItem(at: $0, resultingItemURL: nil)
        }
    ) {
        self.policy = policy
        self.shell = shell
        self.trash = trash
    }

    func update(policy: SafetyPolicy) {
        self.policy = policy
    }

    /// Replaces everything previously registered for a category.
    func register(_ items: [Item], for category: ItemCategory) {
        registry = registry.filter { $0.value.category != category }
        for item in items where item.category == category {
            registry[item.id] = item
        }
    }

    func clean(
        ids: [String], options: CleanOptions,
        progress: @Sendable (CleanOutcome) async -> Void = { _ in }
    ) async -> [CleanOutcome] {
        let known = ids.compactMap { registry[$0] }
            .sorted { ($0.order, $0.id) < ($1.order, $1.id) }
        var outcomes: [CleanOutcome] = []

        for id in ids where registry[id] == nil {
            let placeholder = Item(
                id: id, category: .largeFolders, title: id, subtitle: "", path: nil, size: 0,
                modified: nil, risk: .hasWork, status: "", reason: "", cost: "", action: nil)
            let outcome = CleanOutcome(item: placeholder, freed: 0, trashed: false,
                                       error: CleanError.unknownItem.localizedDescription)
            outcomes.append(outcome)
            await progress(outcome)
        }

        for item in known {
            if Task.isCancelled { break }
            let outcome = await clean(item, options: options)
            if outcome.succeeded { registry[item.id] = nil }
            outcomes.append(outcome)
            await progress(outcome)
        }
        return outcomes
    }

    private func clean(_ item: Item, options: CleanOptions) async -> CleanOutcome {
        var trashed = false
        do {
            guard let action = item.action else { throw CleanError.readOnly }
            let confirmed = options.confirmedHasWork.contains(item.id)
            if item.risk == .hasWork, !confirmed { throw CleanError.notConfirmed }
            let useTrash = options.moveToTrash || item.alwaysTrash
            var freed = item.size

            switch action {
            case .delete(let url):
                try policy.validate(url)
                if FileProbe.exists(url) {
                    try remove(url, useTrash: useTrash)
                    trashed = useTrash
                } else {
                    freed = 0
                }

            case .deleteContents(let url):
                try policy.validate(url)
                let names = try FileManager.default.contentsOfDirectory(atPath: url.path)
                var failures: [String] = []
                for name in names {
                    // A symlink child is removed as a link; its target is untouched.
                    do {
                        try remove(url.appendingPathComponent(name), useTrash: useTrash)
                        trashed = useTrash
                    } catch {
                        failures.append(error.localizedDescription)
                    }
                }
                if !failures.isEmpty {
                    let more = failures.count > 1 ? " (and \(failures.count - 1) more)" : ""
                    throw CleanError.tool(failures[0] + more)
                }

            case .command(let tool, let arguments):
                if let path = item.path { try policy.validate(path) }
                try await runChecked(tool, arguments)
                // Tools such as `pnpm store prune` keep part of the folder; report what really went.
                if let path = item.path {
                    freed = max(item.size - ((try? DiskSizer.measure(path).bytes) ?? 0), 0)
                }

            case .worktreeRemove(let repository, let path):
                try policy.validate(path)
                let force = item.risk == .hasWork && confirmed
                try await runChecked("git", ["-C", repository.path, "worktree", "remove"]
                    + (force ? ["--force"] : []) + ["--", path.path])
            }
            return CleanOutcome(item: item, freed: freed, trashed: trashed, error: nil)
        } catch {
            return CleanOutcome(item: item, freed: 0, trashed: trashed, error: error.localizedDescription)
        }
    }

    private func remove(_ url: URL, useTrash: Bool) throws {
        if useTrash {
            try trash(url)
        } else {
            try FileManager.default.removeItem(at: url)
        }
    }

    private func runChecked(_ tool: String, _ arguments: [String]) async throws {
        let result = try await shell.run(tool, arguments, timeout: 900)
        guard result.succeeded else {
            let text = result.errorText
            throw CleanError.tool(text.isEmpty ? "\(tool) couldn’t finish (status \(result.status))." : text)
        }
    }
}

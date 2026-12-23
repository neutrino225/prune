import Foundation

struct WorktreeEntry: Sendable, Equatable {
    var path: String
    var head: String?
    /// Short branch name; `nil` when detached or bare.
    var branch: String?
    var isBare = false
    var isDetached = false
    var lockedReason: String?
    var prunableReason: String?
}

/// Parses `git worktree list --porcelain`. The first entry is the main checkout.
enum WorktreeParser {
    static func parse(_ output: String) -> [WorktreeEntry] {
        var entries: [WorktreeEntry] = []
        for line in output.split(separator: "\n", omittingEmptySubsequences: true) {
            let parts = line.split(separator: " ", maxSplits: 1).map(String.init)
            guard let key = parts.first else { continue }
            let value = parts.count > 1 ? parts[1] : ""
            if key == "worktree" {
                entries.append(WorktreeEntry(path: value))
                continue
            }
            guard !entries.isEmpty else { continue }
            let last = entries.count - 1
            switch key {
            case "HEAD": entries[last].head = value
            case "branch":
                entries[last].branch = value.hasPrefix("refs/heads/")
                    ? String(value.dropFirst("refs/heads/".count)) : value
            case "bare": entries[last].isBare = true
            case "detached": entries[last].isDetached = true
            case "locked": entries[last].lockedReason = value
            case "prunable": entries[last].prunableReason = value
            default: break
            }
        }
        return entries
    }
}

/// The facts that decide a worktree's status. Pure, so the rules are unit tested.
struct WorktreeFacts: Sendable {
    var folderMissing = false
    var uncommitted = 0
    var mergedIntoDefault = false
    /// Commits reachable from HEAD that are on no remote.
    var unpushed = 0
    var isStale = false
    var touchedToday = false
    var hasLocalSecrets = false
    var checkFailed = false

    var verdict: (risk: Risk, status: String, reason: String) {
        if checkFailed {
            return (.hasWork, "Couldn’t check", "Git couldn’t read this worktree, so it may still hold your work.")
        }
        if folderMissing {
            return unpushed > 0
                ? (.hasWork, "Unsaved commits", "The folder is gone, but Git’s record still holds commits you won’t find anywhere else.")
                : (.safe, "Already gone", "The folder is already gone. Only Git’s record of it is left.")
        }
        if uncommitted > 0 {
            return (.hasWork, "\(uncommitted) uncommitted",
                    "You have \(uncommitted) change\(uncommitted == 1 ? "" : "s") here that you haven’t committed.")
        }
        if !mergedIntoDefault && unpushed > 0 {
            return (.hasWork, "Not pushed", "\(unpushed) commit\(unpushed == 1 ? " exists" : "s exist") only on this Mac.")
        }
        if hasLocalSecrets {
            return (.review, "Has .env files",
                    "Some .env files here differ from your main copy. Removing the worktree removes them too.")
        }
        if mergedIntoDefault {
            return touchedToday
                ? (.review, "Merged today", "Already merged, but you changed it in the last 24 hours.")
                : (.safe, "Merged", "Everything here is committed and merged into your main branch.")
        }
        return isStale
            ? (.review, "Not merged", "Pushed but not merged, and you haven’t used it in a while.")
            : (.review, "Recently used", "Pushed but not merged, and you used it recently.")
    }
}

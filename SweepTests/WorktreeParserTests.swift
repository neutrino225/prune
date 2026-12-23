import Foundation
import Testing
@testable import Sweep

struct WorktreeParserTests {
    @Test func parsesPorcelainOutput() {
        let output = """
        worktree /Users/dev/app
        HEAD a680951f822c203a619fc3baa45574d5c3cd0ff2
        branch refs/heads/main

        worktree /Users/dev/app/.claude/worktrees/with space
        HEAD 16293c83c1c1b4b6b07255b26bf47c589887d0c0
        branch refs/heads/feat/sample-branch
        locked on a portable disk

        worktree /private/tmp/gone
        HEAD b672c4c4f023e328702393e45e54ee7160b630f3
        detached
        prunable gitdir file points to non-existent location

        """
        let entries = WorktreeParser.parse(output)
        #expect(entries.count == 3)
        #expect(entries[0].branch == "main")
        #expect(entries[1].path == "/Users/dev/app/.claude/worktrees/with space")
        #expect(entries[1].branch == "feat/sample-branch")
        #expect(entries[1].lockedReason == "on a portable disk")
        #expect(entries[2].isDetached)
        #expect(entries[2].branch == nil)
        #expect(entries[2].prunableReason != nil)
    }

    @Test func classifiesByWhatCouldBeLost() {
        #expect(WorktreeFacts(uncommitted: 3, mergedIntoDefault: true).verdict.risk == .hasWork)
        #expect(WorktreeFacts(unpushed: 2).verdict.risk == .hasWork)
        #expect(WorktreeFacts(mergedIntoDefault: true, unpushed: 2).verdict.risk == .safe)
        #expect(WorktreeFacts(mergedIntoDefault: true, touchedToday: true).verdict.risk == .review)
        #expect(WorktreeFacts(mergedIntoDefault: true, hasLocalSecrets: true).verdict.risk == .review)
        #expect(WorktreeFacts(isStale: true).verdict.risk == .review)
        #expect(WorktreeFacts(folderMissing: true).verdict.risk == .safe)
        #expect(WorktreeFacts(folderMissing: true, unpushed: 1).verdict.risk == .hasWork)
        #expect(WorktreeFacts(checkFailed: true).verdict.risk == .hasWork)
    }

    /// End to end against a real, throwaway repository.
    @Test func scansAndRemovesWorktreesOfATempRepository() async throws {
        let home = try TempHome()
        try home.directory("projects/app")
        try await home.git("projects/app", ["init", "-q", "-b", "main"])
        try home.file("projects/app/readme")
        try await home.git("projects/app", ["add", "."])
        try await home.git("projects/app", ["commit", "-qm", "first"])
        try await home.git("projects/app", ["worktree", "add", "-q", "-b", "merged", home.path("trees/merged").path])
        try await home.git("projects/app", ["worktree", "add", "-q", "-b", "dirty", home.path("trees/dirty").path])
        try await home.git("projects/app", ["worktree", "add", "-q", "-b", "ahead", home.path("trees/ahead").path])
        try await home.git("projects/app", ["worktree", "add", "-q", "-b", "gone", home.path("trees/gone").path])
        try home.file("trees/dirty/scratch")
        try home.file("trees/ahead/work")
        try await home.git("trees/ahead", ["add", "."])
        try await home.git("trees/ahead", ["commit", "-qm", "work"])
        try FileManager.default.removeItem(at: home.path("trees/gone"))
        try home.file("projects/app/.claude/worktrees/leftover/file")

        // Two days on, so nothing counts as "changed today".
        let context = home.context(now: .now.addingTimeInterval(2 * 86_400))
        let items = try await WorktreeScanner().scan(context).items
        let byTitle = Dictionary(uniqueKeysWithValues: items.map { ($0.title, $0) })

        #expect(byTitle["main"] == nil)
        #expect(byTitle["merged"]?.risk == .safe)
        #expect(byTitle["merged"]?.status == "Merged")
        #expect(byTitle["dirty"]?.risk == .hasWork)
        #expect(byTitle["ahead"]?.status == "Not pushed")
        #expect(byTitle["gone"]?.status == "Already gone")
        #expect(byTitle["leftover"]?.status == "Not linked")

        let cleaner = Cleaner(policy: context.policy, shell: Shell())
        await cleaner.register(items, for: .worktrees)
        let ids = ["merged", "gone"].compactMap { byTitle[$0]?.id }
        let outcomes = await cleaner.clean(ids: ids, options: CleanOptions())
        #expect(outcomes.compactMap(\.error) == [])
        #expect(!home.exists("trees/merged"))
        #expect(home.exists("trees/dirty/scratch"))

        // A Safe item that became dirty after the scan is refused by git itself.
        try await home.git("projects/app", ["worktree", "add", "-q", "-b", "late", home.path("trees/late").path])
        let again = try await WorktreeScanner().scan(context).items
        let late = try #require(again.first { $0.title == "late" })
        #expect(late.risk == .safe)
        try home.file("trees/late/new")
        await cleaner.register(again, for: .worktrees)
        let refused = await cleaner.clean(ids: [late.id], options: CleanOptions())
        #expect(refused.first?.succeeded == false)
        #expect(home.exists("trees/late/new"))
    }
}

import Foundation
import Testing
@testable import Prune

struct CleanerTests {
    private func cleaner(_ home: TempHome, shell: FakeShell = FakeShell()) -> Cleaner {
        Cleaner(policy: home.policy, shell: shell, trash: { _ in Issue.record("Trash was not expected") })
    }

    @Test func deletesARegisteredFolder() async throws {
        let home = try TempHome()
        try home.file("projects/app/node_modules/pkg/index.js")
        let target = home.path("projects/app/node_modules")
        let cleaner = cleaner(home)
        await cleaner.register([makeItem("a", path: target, action: .delete(target))], for: .dependencies)

        let outcomes = await cleaner.clean(ids: ["a"], options: CleanOptions())
        #expect(outcomes.map(\.succeeded) == [true])
        #expect(!home.exists("projects/app/node_modules"))
        #expect(home.exists("projects/app"))
    }

    @Test func refusesItemsNoScannerProduced() async throws {
        let home = try TempHome()
        try home.file("keep/data")
        let outcomes = await cleaner(home).clean(ids: [home.path("keep").path], options: CleanOptions())
        #expect(outcomes.first?.succeeded == false)
        #expect(home.exists("keep/data"))
    }

    @Test func rescanningReplacesTheRegistry() async throws {
        let home = try TempHome()
        let target = try home.directory("cache")
        let cleaner = cleaner(home)
        await cleaner.register([makeItem("a", path: target, action: .delete(target))], for: .dependencies)
        await cleaner.register([], for: .dependencies)
        let outcomes = await cleaner.clean(ids: ["a"], options: CleanOptions())
        #expect(outcomes.first?.succeeded == false)
        #expect(home.exists("cache"))
    }

    @Test func refusesADeniedPath() async throws {
        let home = try TempHome()
        try home.file("Documents/thesis")
        let documents = home.path("Documents")
        let cleaner = cleaner(home)
        await cleaner.register([makeItem("a", path: documents, action: .deleteContents(documents))], for: .dependencies)
        let outcomes = await cleaner.clean(ids: ["a"], options: CleanOptions())
        #expect(outcomes.first?.error == SafetyViolation.protectedFolder.errorDescription)
        #expect(home.exists("Documents/thesis"))
    }

    @Test func refusesAPathThatBecameASymlink() async throws {
        let home = try TempHome()
        try home.file("real/data")
        let target = try home.directory("cache")
        let cleaner = cleaner(home)
        await cleaner.register([makeItem("a", path: target, action: .deleteContents(target))], for: .dependencies)
        try FileManager.default.removeItem(at: target)
        try FileManager.default.createSymbolicLink(at: target, withDestinationURL: home.path("real"))

        let outcomes = await cleaner.clean(ids: ["a"], options: CleanOptions())
        #expect(outcomes.first?.succeeded == false)
        #expect(home.exists("real/data"))
    }

    @Test func emptyingAFolderLeavesLinkTargetsAlone() async throws {
        let home = try TempHome()
        try home.file("real/data")
        try home.file("cache/junk")
        let target = home.path("cache")
        try FileManager.default.createSymbolicLink(at: home.path("cache/link"), withDestinationURL: home.path("real"))
        let cleaner = cleaner(home)
        await cleaner.register([makeItem("a", path: target, action: .deleteContents(target))], for: .dependencies)

        _ = await cleaner.clean(ids: ["a"], options: CleanOptions())
        #expect(try FileManager.default.contentsOfDirectory(atPath: target.path).isEmpty)
        #expect(home.exists("real/data"))
    }

    @Test func hasWorkNeedsConfirmationAndOnlyThenForces() async throws {
        let home = try TempHome()
        let tree = try home.directory("wt")
        let shell = FakeShell(available: ["git"])
        let cleaner = cleaner(home, shell: shell)
        let item = makeItem("w", category: .worktrees, path: tree, risk: .hasWork,
                            action: .worktreeRemove(repository: home.path("repo"), path: tree))
        await cleaner.register([item], for: .worktrees)

        let refused = await cleaner.clean(ids: ["w"], options: CleanOptions())
        #expect(refused.first?.succeeded == false)
        #expect(shell.calls.isEmpty)

        _ = await cleaner.clean(ids: ["w"], options: CleanOptions(confirmedHasWork: ["w"]))
        #expect(shell.calls.first?.contains("--force") == true)
    }

    @Test func safeWorktreesAreNeverForced() async throws {
        let home = try TempHome()
        let tree = try home.directory("wt")
        let shell = FakeShell(available: ["git"])
        let cleaner = cleaner(home, shell: shell)
        let item = makeItem("w", category: .worktrees, path: tree,
                            action: .worktreeRemove(repository: home.path("repo"), path: tree))
        await cleaner.register([item], for: .worktrees)
        _ = await cleaner.clean(ids: ["w"], options: CleanOptions(confirmedHasWork: ["w"]))
        #expect(shell.calls == [["git", "-C", home.path("repo").path, "worktree", "remove", "--", tree.path]])
    }

    @Test func keepsTheToolsErrorText() async throws {
        let home = try TempHome()
        let shell = FakeShell(status: 1, stderr: "image is being used by stopped container")
        let cleaner = cleaner(home, shell: shell)
        let item = makeItem("d", category: .docker,
                            action: .command(tool: "docker", arguments: ["image", "rm", "x"]))
        await cleaner.register([item], for: .docker)
        let outcomes = await cleaner.clean(ids: ["d"], options: CleanOptions())
        #expect(outcomes.first?.error == "image is being used by stopped container")
        #expect(outcomes.first?.freed == 0)
    }
}

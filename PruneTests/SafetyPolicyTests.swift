import Foundation
import Testing
@testable import Prune

struct SafetyPolicyTests {
    @Test func rejectsRootHomeAndProtectedFolders() throws {
        let home = try TempHome()
        for name in ["Documents", "Desktop", "Library"] { try home.directory(name) }
        let policy = home.policy
        #expect(throws: SafetyViolation.protectedFolder) { try policy.validate(URL(fileURLWithPath: "/")) }
        #expect(throws: SafetyViolation.protectedFolder) { try policy.validate(home.url) }
        for name in ["Documents", "Desktop", "Library", "documents"] {
            #expect(throws: SafetyViolation.protectedFolder) { try policy.validate(home.path(name)) }
        }
    }

    @Test func rejectsPathsOutsideHomeAndTraversal() throws {
        let home = try TempHome()
        #expect(throws: SafetyViolation.outsideHome) { try home.policy.validate(URL(fileURLWithPath: "/usr/local")) }
        #expect(throws: SafetyViolation.notAbsolute) { try home.policy.validate(home.path("a/../..")) }
    }

    @Test func rejectsSymlinksAndSymlinkedParents() throws {
        let home = try TempHome()
        let outside = try TempHome()
        try outside.file("victim/data")
        try home.directory("caches")
        try FileManager.default.createSymbolicLink(at: home.path("caches/link"), withDestinationURL: outside.url)
        #expect(throws: SafetyViolation.symlink) { try home.policy.validate(home.path("caches/link")) }
        #expect(throws: SafetyViolation.outsideHome) { try home.policy.validate(home.path("caches/link/victim")) }
    }

    @Test func rejectsMainWorkingTreesAndScanRoots() throws {
        let home = try TempHome()
        try home.directory("projects/app/.git")
        var policy = home.policy
        policy.protectedRoots = [home.path("projects")]
        #expect(throws: SafetyViolation.mainWorkingTree) { try policy.validate(home.path("projects/app")) }
        #expect(throws: SafetyViolation.protectedFolder) { try policy.validate(home.path("projects")) }
    }

    @Test func acceptsOrdinaryFoldersAndLinkedWorktrees() throws {
        let home = try TempHome()
        try home.directory("projects/app/node_modules")
        try home.file("worktrees/feature/.git")
        try home.policy.validate(home.path("projects/app/node_modules"))
        try home.policy.validate(home.path("worktrees/feature"))
    }
}

import Foundation
import Testing
@testable import Prune

struct DependencyScannerTests {
    private let old = Date.now.addingTimeInterval(-90 * 86_400)

    @Test func findsArtifactsAndJudgesAge() async throws {
        let home = try TempHome()
        try home.file("projects/stale/package.json", modified: old)
        try home.file("projects/stale/node_modules/a/node_modules/b.js")
        try home.file("projects/fresh/package.json")
        try home.file("projects/fresh/.next/cache")
        try home.file("projects/rust/Cargo.toml", modified: old)
        try home.file("projects/rust/target/out")
        try home.file("projects/notrust/target/notes")

        let items = try await DependencyScanner().scan(home.context()).items
        let byPath = Dictionary(uniqueKeysWithValues: items.map { ("\($0.subtitle)/\($0.title)", $0) })
        #expect(Set(byPath.keys) == ["stale/node_modules", "fresh/.next", "rust/target"])
        #expect(byPath["stale/node_modules"]?.risk == .safe)
        #expect(byPath["fresh/.next"]?.risk == .review)
    }

    @Test func distNeedsToBeIgnoredAndUntracked() async throws {
        let home = try TempHome()
        try home.directory("projects/app")
        try await home.git("projects/app", ["init", "-q", "-b", "main"])
        try home.file("projects/app/Pods/tracked")
        try await home.git("projects/app", ["add", "Pods"])
        try await home.git("projects/app", ["commit", "-qm", "vendored"])
        try "dist/\n".write(to: home.path("projects/app/.gitignore"), atomically: true, encoding: .utf8)
        try home.file("projects/app/dist/bundle.js")
        try home.file("projects/app/build/handwritten.sh")

        let items = try await DependencyScanner().scan(home.context()).items
        #expect(items.map(\.title) == ["dist"])
    }

    @Test func doesNotFollowSymlinks() async throws {
        let home = try TempHome()
        try home.file("elsewhere/node_modules/x")
        try home.directory("projects/app")
        try FileManager.default.createSymbolicLink(
            at: home.path("projects/app/linked"), withDestinationURL: home.path("elsewhere"))
        let items = try await DependencyScanner().scan(home.context()).items
        #expect(items.isEmpty)
    }
}

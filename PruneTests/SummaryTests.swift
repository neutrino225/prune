import Foundation
import Testing
@testable import Prune

struct SummaryTests {
    private let tree = URL(fileURLWithPath: "/h/wt")

    private var items: [ItemCategory: [Item]] {
        [
            .worktrees: [makeItem("w", category: .worktrees, path: tree, size: 300, status: "Merged",
                                  action: .delete(tree))],
            .dependencies: [
                makeItem("nested", path: tree.appendingPathComponent("node_modules"), size: 200,
                         action: .delete(tree)),
                makeItem("other", path: URL(fileURLWithPath: "/h/app/node_modules"), size: 100, risk: .review,
                         action: .delete(tree)),
            ],
        ]
    }

    @Test func sharesCountNestedFoldersOnce() {
        let shares = Summary.shares(of: items)
        #expect(shares.map(\.bytes) == [300, 100])
        #expect(shares.map(\.fraction) == [0.75, 0.25])
    }

    @Test func recommendsOnlySafeItemsLargestFirst() {
        #expect(Summary.recommendations(from: items).isEmpty)
        let recommendations = Summary.recommendations(from: items, minimum: 1)
        #expect(recommendations.map(\.category) == [.worktrees, .dependencies])
        #expect(recommendations.first?.detail == "Remove 1 merged worktree. Your branches stay.")
        #expect(recommendations.last?.bytes == 200)
    }

    @Test func confirmationCountsOnlyWhatWillBeDeleted() {
        let url = URL(fileURLWithPath: "/h/x")
        let selected = [
            makeItem("a", action: .delete(url)),
            makeItem("b", risk: .hasWork, action: .delete(url)),
        ]
        let kept = CleanConfirmation(selected: selected, includeHasWork: false, moveToTrash: false)
        #expect(kept.title == "Delete 1 item?")
        #expect(kept.button == "Delete 1 Item")
        let all = CleanConfirmation(selected: selected, includeHasWork: true, moveToTrash: false)
        #expect(all.button == "Delete 2 Items")
        #expect(all.hasWork.map(\.id) == ["b"])
    }
}

struct StoreTests {
    @Test func scanAndHistorySurviveARoundTrip() throws {
        let home = try TempHome()
        let store = Store(directory: home.path("support"))
        #expect(store.loadScan() == nil)
        #expect(store.loadHistory().cleans.isEmpty)

        let item = Item(
            id: "worktree:/x", category: .worktrees, title: "feature", subtitle: "repo",
            path: URL(fileURLWithPath: "/x"), size: 42, modified: Date(timeIntervalSince1970: 1_000), risk: .safe,
            status: "Merged", reason: "r", cost: "c",
            action: .worktreeRemove(repository: URL(fileURLWithPath: "/repo"), path: URL(fileURLWithPath: "/x")))
        store.save(SavedScan(date: Date(timeIntervalSince1970: 2_000), items: [.worktrees: [item]], notes: [.docker: "n"]))
        var history = History()
        history.cleans.append(CleanRecord(
            date: .now, freed: 10, trashed: 5,
            entries: [.init(title: "feature", subtitle: "repo", category: .worktrees, freed: 10)], kept: 1))
        store.save(history)

        let scan = try #require(store.loadScan())
        #expect(scan.items[.worktrees] == [item])
        #expect(scan.notes[.docker] == "n")
        #expect(scan.date == Date(timeIntervalSince1970: 2_000))
        #expect(store.loadHistory().totalFreed == 15)
    }
}

struct InsightsTests {
    private func item(
        _ id: String, _ category: ItemCategory = .worktrees, path: String, size: Int64, risk: Risk = .safe,
        subtitle: String = "app", daysOld: Double = 1
    ) -> Item {
        Item(id: id, category: category, title: id, subtitle: subtitle, path: URL(fileURLWithPath: path), size: size,
             modified: Date.now.addingTimeInterval(-daysOld * 86_400), risk: risk, status: "", reason: "", cost: "",
             action: .delete(URL(fileURLWithPath: path)))
    }

    @Test func groupsWorktreesByWhoMadeThem() {
        let groups = Insights.agents([
            item("a", path: "/r/app/.claude/worktrees/a", size: 10),
            item("b", path: "/r/app/.claude/worktrees/b", size: 5, risk: .hasWork),
            item("c", path: "/Users/me/.cursor/worktrees/app/c", size: 30),
            item("d", path: "/r/app-feature", size: 100),
        ])
        #expect(groups.map(\.name) == ["Cursor", "Claude Code", "Made by you"])
        #expect(groups[1].count == 2)
        #expect(groups[1].bytes == 15)
        #expect(groups[1].safeIDs == ["a"])
    }

    @Test func agesCountNestedFoldersOnce() {
        let buckets = Insights.ages([
            item("w", path: "/r/w", size: 100, daysOld: 45),
            item("n", .dependencies, path: "/r/w/node_modules", size: 60, daysOld: 45),
            item("fresh", .dependencies, path: "/r/x/node_modules", size: 7, daysOld: 2),
        ])
        #expect(buckets.map(\.bytes) == [7, 0, 100, 0])
    }

    @Test func projectsAreRankedBySize() {
        let projects = Insights.projects([
            .worktrees: [item("w", path: "/r/w", size: 100, subtitle: "shop")],
            .dependencies: [
                item("n", .dependencies, path: "/r/w/node_modules", size: 60, subtitle: "shop"),
                item("t", .dependencies, path: "/r/tool/target", size: 500, risk: .review, subtitle: "tool"),
            ],
        ])
        #expect(projects.map(\.name) == ["tool", "shop"])
        #expect(projects[0].category == .dependencies)
        #expect(projects[1].bytes == 100)
        #expect(projects[1].detail == "1 worktree")
    }

    @Test func trendIgnoresCleanUps() throws {
        let day = 86_400.0
        let now = Date.now
        let samples = [(-4.0, 100), (-3, 90), (-2, 130), (0, 110)].map {
            SpaceSample(date: now.addingTimeInterval($0.0 * day), free: Int64($0.1))
        }
        let trend = try #require(Insights.trend(samples, now: now))
        #expect(abs(trend.bytesPerDay - 7.5) < 0.01)
        #expect(Insights.trend(Array(samples.suffix(1)), now: now) == nil)
    }
}

struct ToolLocatorTests {
    private actor Answers {
        var calls = 0
        func next(_ directory: String) -> [String]? {
            calls += 1
            return calls == 1 ? nil : [directory]
        }
    }

    @Test func aFailedShellLookupIsTriedAgain() async throws {
        let home = try TempHome()
        let tool = try home.file("tools/sometool")
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: tool.path)
        let answers = Answers()
        let directory = home.path("tools").path
        let locator = ToolLocator(home: home.url) { await answers.next(directory) }

        #expect(await locator.locate("sometool") == nil)
        #expect(await locator.locate("sometool") == tool.path)
        #expect(await locator.locate("sometool") == tool.path)
        #expect(await answers.calls == 2)
    }
}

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

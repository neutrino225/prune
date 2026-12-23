import Foundation
import Testing
@testable import Prune

struct DiskSizerTests {
    @Test func countsAllocatedBytesIncludingHiddenFiles() throws {
        let home = try TempHome()
        try home.file("tree/a", bytes: 100_000)
        try home.file("tree/.hidden/b", bytes: 100_000)
        let bytes = try DiskSizer.measure(home.path("tree")).bytes
        #expect(bytes >= 200_000 && bytes < 300_000)
    }

    @Test func ignoresSymlinkTargetsAndCountsHardLinksOnce() throws {
        let home = try TempHome()
        try home.file("outside/big", bytes: 1_000_000)
        let original = try home.file("tree/a", bytes: 100_000)
        try FileManager.default.linkItem(at: original, to: home.path("tree/hard"))
        try FileManager.default.createSymbolicLink(at: home.path("tree/soft"), withDestinationURL: home.path("outside"))
        let bytes = try DiskSizer.measure(home.path("tree")).bytes
        #expect(bytes >= 100_000 && bytes < 200_000)
    }

    @Test func newestDateSkipsNodeModules() throws {
        let home = try TempHome()
        let old = Date.now.addingTimeInterval(-10 * 86_400)
        try home.file("tree/src", modified: old)
        try home.file("tree/node_modules/fresh")
        try FileManager.default.setAttributes([.modificationDate: old], ofItemAtPath: home.path("tree").path)
        let newest = try #require(DiskSizer.measure(home.path("tree")).newest)
        #expect(abs(newest.timeIntervalSince(old)) < 2)
    }

    @Test func stopsWhenCancelled() async throws {
        let home = try TempHome()
        for index in 0..<600 { try home.file("tree/\(index)", bytes: 1) }
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try DiskSizer.measure(home.path("tree"))
        }
        await #expect(throws: CancellationError.self) { try await task.value }
    }
}

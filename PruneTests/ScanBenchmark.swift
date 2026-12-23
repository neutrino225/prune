import Foundation
import Testing
@testable import Prune

/// Times the slow scanners against this Mac. Read-only, and skipped unless
/// PRUNE_BENCH is set (pass TEST_RUNNER_PRUNE_BENCH=1 to xcodebuild).
struct ScanBenchmark {
    @Test(.enabled(if: ProcessInfo.processInfo.environment["PRUNE_BENCH"] != nil))
    func timeSlowScanners() async throws {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let roots = ["projects", "personal_projects"].map { home.appendingPathComponent($0, isDirectory: true) }
        let context = ScanContext(home: home, scanRoots: roots, staleDays: 30, shell: Shell(home: home))
        var lines: [String] = []
        for scanner in [WorktreeScanner(), DependencyScanner()] as [any ItemScanner] {
            let start = Date.now
            let result = try await scanner.scan(context)
            let total = result.items.reduce(Int64(0)) { $0 + $1.size }
            lines.append("BENCH \(scanner.category.rawValue) \(String(format: "%.1f", Date.now.timeIntervalSince(start)))s items=\(result.items.count) bytes=\(total)")
        }
        let out = ProcessInfo.processInfo.environment["PRUNE_BENCH"] ?? ""
        try lines.joined(separator: "\n").write(toFile: out, atomically: true, encoding: .utf8)
    }
}

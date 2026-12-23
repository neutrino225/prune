import Foundation
@testable import Prune

/// A throwaway "home" under the system temp directory. Tests touch nothing else.
final class TempHome: Sendable {
    let url: URL

    init() throws {
        let base = FileManager.default.temporaryDirectory
            .appendingPathComponent("prune-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        url = URL(fileURLWithPath: SafetyPolicy.canonical(base), isDirectory: true)
    }

    deinit { try? FileManager.default.removeItem(at: url) }

    func path(_ relative: String) -> URL { url.appendingPathComponent(relative) }

    @discardableResult
    func directory(_ relative: String) throws -> URL {
        let target = path(relative)
        try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
        return target
    }

    @discardableResult
    func file(_ relative: String, bytes: Int = 16, modified: Date? = nil) throws -> URL {
        let target = path(relative)
        try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(repeating: 7, count: bytes).write(to: target)
        if let modified {
            try FileManager.default.setAttributes([.modificationDate: modified], ofItemAtPath: target.path)
        }
        return target
    }

    func exists(_ relative: String) -> Bool { FileManager.default.fileExists(atPath: path(relative).path) }

    var policy: SafetyPolicy { SafetyPolicy(home: url) }

    func context(shell: any CommandRunning = Shell(), roots: [String] = ["projects"], now: Date = .now) -> ScanContext {
        ScanContext(home: url, scanRoots: roots.map(path), staleDays: 30, now: now, shell: shell)
    }

    /// Runs git inside the temp home only, isolated from the user's configuration.
    func git(_ relative: String, _ arguments: [String]) async throws {
        let directory = path(relative)
        precondition(directory.path.hasPrefix(url.path))
        let result = try await Shell.execute(
            "/usr/bin/git",
            ["-C", directory.path, "-c", "user.name=Test", "-c", "user.email=test@example.invalid",
             "-c", "commit.gpgsign=false"] + arguments,
            environment: ["GIT_CONFIG_GLOBAL": "/dev/null", "GIT_CONFIG_NOSYSTEM": "1", "HOME": url.path],
            timeout: 30)
        guard result.succeeded else { throw ShellError.toolNotFound("git: \(result.stderr)") }
    }
}

/// Records commands instead of running them.
final class FakeShell: CommandRunning, @unchecked Sendable {
    private let lock = NSLock()
    private var recorded: [[String]] = []
    private let available: Set<String>
    private let result: CommandResult

    init(available: Set<String> = ["docker"], status: Int32 = 0, stdout: String = "", stderr: String = "") {
        self.available = available
        self.result = CommandResult(status: status, stdout: stdout, stderr: stderr)
    }

    var calls: [[String]] { lock.withLock { recorded } }

    func isAvailable(_ tool: String) async -> Bool { available.contains(tool) }

    func run(_ tool: String, _ arguments: [String], timeout: TimeInterval) async throws -> CommandResult {
        guard available.contains(tool) else { throw ShellError.toolNotFound(tool) }
        lock.withLock { recorded.append([tool] + arguments) }
        return result
    }
}

func makeItem(
    _ id: String, category: ItemCategory = .dependencies, path: URL? = nil, size: Int64 = 100,
    risk: Risk = .safe, status: String = "", action: CleanAction?
) -> Item {
    Item(id: id, category: category, title: id, subtitle: "", path: path, size: size, modified: nil,
         risk: risk, status: status, reason: "", cost: "", action: action)
}

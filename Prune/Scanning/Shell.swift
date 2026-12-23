import Foundation

struct CommandResult: Sendable {
    var status: Int32
    var stdout: String
    var stderr: String

    var succeeded: Bool { status == 0 }

    /// The tool's own words, for error reporting.
    var errorText: String {
        let text = stderr.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? stdout.trimmingCharacters(in: .whitespacesAndNewlines) : text
    }
}

enum ShellError: LocalizedError, Equatable {
    case toolNotFound(String)
    case timedOut(String)

    var errorDescription: String? {
        switch self {
        case .toolNotFound(let tool): "Prune couldn’t find \(tool) on this Mac."
        case .timedOut(let tool): "\(tool) took too long, so Prune stopped waiting."
        }
    }
}

protocol CommandRunning: Sendable {
    func run(_ tool: String, _ arguments: [String], timeout: TimeInterval) async throws -> CommandResult
    func isAvailable(_ tool: String) async -> Bool
}

extension CommandRunning {
    func run(_ tool: String, _ arguments: [String]) async throws -> CommandResult {
        try await run(tool, arguments, timeout: 120)
    }
}

/// Finds developer tools; an app launched from Finder has only a minimal `PATH`.
actor ToolLocator {
    private let home: URL
    /// Asks the login shell for its `PATH`; `nil` when the shell didn't answer.
    private let lookup: @Sendable () async -> [String]?
    private var loginPath: [String]?
    private var pending: Task<[String]?, Never>?

    init(home: URL, lookup: (@Sendable () async -> [String]?)? = nil) {
        self.home = home
        self.lookup = lookup ?? Self.askLoginShell
    }

    var standardDirectories: [String] {
        ["/opt/homebrew/bin", "/usr/local/bin", "/usr/bin"]
            // Version managers put their tools behind shims in these folders.
            + [".bun/bin", ".cargo/bin", "Library/pnpm", ".local/bin", ".local/share/mise/shims",
               ".asdf/shims", ".volta/bin"].map {
                home.appendingPathComponent($0).path
            }
    }

    func locate(_ tool: String) async -> String? {
        if let found = Self.find(tool, in: standardDirectories) { return found }
        return Self.find(tool, in: await loginShellDirectories())
    }

    func searchPath() async -> String {
        let all = await loginShellDirectories() + standardDirectories + ["/bin", "/usr/sbin", "/sbin"]
        var seen = Set<String>()
        return all.filter { seen.insert($0).inserted }.joined(separator: ":")
    }

    /// Starts the login-shell lookup early, while the Mac is still quiet.
    func warmUp() async {
        _ = await loginShellDirectories()
    }

    private static func find(_ tool: String, in directories: [String]) -> String? {
        directories.lazy
            .map { $0 + "/" + tool }
            .first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    /// Remembered once it succeeds. A failed lookup is tried again next time, and
    /// callers arriving together share one lookup. It runs outside the caller's
    /// task, so cancelling a scan can't cut it short.
    private func loginShellDirectories() async -> [String] {
        if let loginPath { return loginPath }
        let task = pending ?? Task.detached { [lookup] in await lookup() }
        pending = task
        let found = await task.value
        if pending == task { pending = nil }
        if let found { loginPath = found }
        return found ?? []
    }

    /// The command string is fixed; nothing is interpolated into it. A busy Mac
    /// can take many seconds to start an interactive shell, hence the long limit.
    private static let askLoginShell: @Sendable () async -> [String]? = {
        let shell = ProcessInfo.processInfo.environment["SHELL"] ?? "/bin/zsh"
        let result = try? await Shell.execute(
            shell, ["-ilc", "printf '\\n__PATH__%s\\n' \"$PATH\""],
            environment: ProcessInfo.processInfo.environment, timeout: 45)
        guard let line = result?.stdout.split(separator: "\n").first(where: { $0.hasPrefix("__PATH__") }) else {
            return nil
        }
        return line.dropFirst("__PATH__".count).split(separator: ":").map(String.init)
    }
}

/// Runs tools with argument arrays through `Process`. Never builds shell strings.
struct Shell: CommandRunning {
    private let locator: ToolLocator
    private let home: URL

    init(home: URL = FileManager.default.homeDirectoryForCurrentUser) {
        self.home = home
        self.locator = ToolLocator(home: home)
    }

    func warmUp() async { await locator.warmUp() }

    func isAvailable(_ tool: String) async -> Bool {
        await locator.locate(tool) != nil
    }

    func run(_ tool: String, _ arguments: [String], timeout: TimeInterval) async throws -> CommandResult {
        guard let executable = await locator.locate(tool) else { throw ShellError.toolNotFound(tool) }
        var environment = ProcessInfo.processInfo.environment
        environment["PATH"] = await locator.searchPath()
        // Keep scans read-only: `git status` must not rewrite the index.
        environment["GIT_OPTIONAL_LOCKS"] = "0"
        environment["GIT_TERMINAL_PROMPT"] = "0"
        // `simctl` needs full Xcode even when xcode-select points at the Command Line Tools.
        let xcode = "/Applications/Xcode.app/Contents/Developer"
        if tool == "xcrun", FileManager.default.fileExists(atPath: xcode) {
            environment["DEVELOPER_DIR"] = xcode
        }
        return try await Self.execute(executable, arguments, environment: environment,
                                      directory: home, timeout: timeout)
    }

    static func execute(
        _ executable: String, _ arguments: [String], environment: [String: String],
        directory: URL? = nil, timeout: TimeInterval
    ) async throws -> CommandResult {
        try Task.checkCancellation()
        // Output goes to files so a chatty tool can never fill a pipe and deadlock.
        let scratch = FileManager.default.temporaryDirectory
            .appendingPathComponent("prune-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: scratch) }
        let outURL = scratch.appendingPathComponent("out")
        let errURL = scratch.appendingPathComponent("err")
        FileManager.default.createFile(atPath: outURL.path, contents: nil)
        FileManager.default.createFile(atPath: errURL.path, contents: nil)

        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.environment = environment
        process.currentDirectoryURL = directory
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = try FileHandle(forWritingTo: outURL)
        process.standardError = try FileHandle(forWritingTo: errURL)

        let box = ProcessBox(process)
        let status: Int32 = try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                box.process.terminationHandler = { finished in
                    continuation.resume(returning: finished.terminationStatus)
                }
                do {
                    try box.start(timeout: timeout)
                } catch {
                    box.process.terminationHandler = nil
                    continuation.resume(throwing: error)
                }
            }
        } onCancel: {
            box.cancel()
        }
        try Task.checkCancellation()
        if box.didTimeOut { throw ShellError.timedOut((executable as NSString).lastPathComponent) }

        return CommandResult(
            status: status,
            stdout: String(decoding: (try? Data(contentsOf: outURL)) ?? Data(), as: UTF8.self),
            stderr: String(decoding: (try? Data(contentsOf: errURL)) ?? Data(), as: UTF8.self))
    }
}

/// Lock-protected access to a `Process` from cancellation and timeout handlers.
private final class ProcessBox: @unchecked Sendable {
    let process: Process
    private let lock = NSLock()
    private var cancelled = false
    private var timedOut = false

    init(_ process: Process) {
        self.process = process
    }

    var didTimeOut: Bool { lock.withLock { timedOut } }

    func start(timeout: TimeInterval) throws {
        try lock.withLock {
            try process.run()
            if cancelled { process.terminate() }
        }
        DispatchQueue.global().asyncAfter(deadline: .now() + timeout) { [weak self] in
            guard let self else { return }
            lock.withLock {
                if process.isRunning {
                    timedOut = true
                    process.terminate()
                }
            }
        }
    }

    func cancel() {
        lock.withLock {
            cancelled = true
            if process.isRunning { process.terminate() }
        }
    }
}

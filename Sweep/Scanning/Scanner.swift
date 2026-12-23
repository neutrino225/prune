import Foundation

/// Everything a scanner needs; injectable so tests run against temp folders.
struct ScanContext: Sendable {
    var home: URL
    var scanRoots: [URL]
    var staleDays: Int
    var now: Date = .now
    var shell: any CommandRunning

    var policy: SafetyPolicy { SafetyPolicy(home: home, protectedRoots: scanRoots) }

    func isStale(_ date: Date?) -> Bool {
        guard let date else { return false }
        return now.timeIntervalSince(date) > Double(staleDays) * 86_400
    }

    func abbreviate(_ url: URL) -> String {
        url.path.hasPrefix(home.path + "/") ? "~" + url.path.dropFirst(home.path.count) : url.path
    }
}

struct ScanResult: Sendable {
    var items: [Item]
    /// Extra line for the category header.
    var note: String?
}

/// The category cannot be scanned (tool missing, daemon stopped).
struct ScanUnavailable: Error, Sendable, Equatable {
    enum Kind: Sendable { case toolMissing, daemonStopped, failed }
    var kind: Kind
    var message: String
}

/// Named to avoid clashing with Foundation's `Scanner`.
protocol ItemScanner: Sendable {
    var category: ItemCategory { get }
    func scan(_ context: ScanContext) async throws -> ScanResult
}

/// Directory helpers that never follow symlinks.
enum FileProbe {
    static func exists(_ url: URL) -> Bool {
        FileManager.default.fileExists(atPath: url.path)
    }

    static func isSymlink(_ url: URL) -> Bool {
        (try? FileManager.default.destinationOfSymbolicLink(atPath: url.path)) != nil
    }

    static func isRealDirectory(_ url: URL) -> Bool {
        var isDirectory: ObjCBool = false
        return !isSymlink(url)
            && FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory)
            && isDirectory.boolValue
    }

    /// Real (non-symlink) subdirectories, hidden ones included.
    static func subdirectories(of url: URL) -> [URL] {
        // One directory read gives each child's type, so nothing is checked per child.
        guard let directory = opendir(url.path) else { return [] }
        defer { closedir(directory) }
        var names: [String] = []
        while let entry = readdir(directory) {
            let type = entry.pointee.d_type
            guard type == DT_DIR || type == DT_UNKNOWN else { continue }
            let name = withUnsafePointer(to: &entry.pointee.d_name) {
                $0.withMemoryRebound(to: CChar.self, capacity: Int(entry.pointee.d_namlen) + 1) { String(cString: $0) }
            }
            if name == "." || name == ".." { continue }
            // Some file systems don't report the type; check those the slow way.
            if type == DT_UNKNOWN, !isRealDirectory(url.appendingPathComponent(name)) { continue }
            names.append(name)
        }
        return names.sorted().map { url.appendingPathComponent($0, isDirectory: true) }
    }
}

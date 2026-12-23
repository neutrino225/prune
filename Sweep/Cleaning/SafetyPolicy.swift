import Foundation

/// Why a path may not be deleted.
enum SafetyViolation: LocalizedError, Equatable {
    case notAbsolute, outsideHome, protectedFolder, symlink, mainWorkingTree

    var errorDescription: String? {
        switch self {
        case .notAbsolute: "Sweep couldn’t read this location, so it left it alone."
        case .outsideHome: "Sweep only removes things inside your home folder."
        case .protectedFolder: "Sweep always leaves this folder alone."
        case .symlink: "This is a shortcut to another place, so Sweep left it alone."
        case .mainWorkingTree: "This is your main copy of a repository, so Sweep left it alone."
        }
    }
}

/// The hard deny-list. Checked again at delete time, regardless of what a scanner said.
struct SafetyPolicy: Sendable {
    let home: URL
    /// Scan roots and known repositories: neither they nor their parents may be deleted.
    var protectedRoots: [URL] = []

    private static let protectedNames = [
        "Documents", "Desktop", "Downloads", "Library", "Pictures", "Movies", "Music",
        "Applications", ".ssh", ".gnupg", "Library/Application Support", "Library/Containers",
        "Library/Keychains", "Library/Mobile Documents", "Library/Preferences",
        "Library/Developer",
    ]

    func validate(_ url: URL) throws {
        guard url.isFileURL, url.path.hasPrefix("/"), !url.pathComponents.contains("..") else {
            throw SafetyViolation.notAbsolute
        }
        if FileProbe.isSymlink(url) { throw SafetyViolation.symlink }

        // Compare real paths, so a symlinked parent cannot smuggle a delete elsewhere.
        // The file system is case-insensitive, so comparisons are too.
        let path = Self.canonical(url).lowercased()
        let homePath = Self.canonical(home).lowercased()

        if path == "/" || path == homePath { throw SafetyViolation.protectedFolder }
        guard path.hasPrefix(homePath + "/") else { throw SafetyViolation.outsideHome }
        for name in Self.protectedNames where path == homePath + "/" + name.lowercased() {
            throw SafetyViolation.protectedFolder
        }
        for root in protectedRoots {
            let rootPath = Self.canonical(root).lowercased()
            if rootPath == path || rootPath.hasPrefix(path + "/") { throw SafetyViolation.protectedFolder }
        }
        // A `.git` directory marks a main checkout; linked worktrees have a `.git` file.
        if FileProbe.isRealDirectory(url.appendingPathComponent(".git")) {
            throw SafetyViolation.mainWorkingTree
        }
    }

    /// Resolves symlinks with `realpath`, keeping any trailing components that do not exist.
    static func canonical(_ url: URL) -> String {
        var existing = url.path
        var missing: [String] = []
        while true {
            if let resolved = realpath(existing, nil) {
                defer { free(resolved) }
                return missing.reversed().reduce(String(cString: resolved)) {
                    ($0 as NSString).appendingPathComponent($1)
                }
            }
            if existing == "/" || existing.isEmpty { return url.path }
            missing.append((existing as NSString).lastPathComponent)
            existing = (existing as NSString).deletingLastPathComponent
        }
    }
}

import Foundation

struct PackageCacheScanner: ItemScanner {
    let category = ItemCategory.packageCaches

    private struct Cache {
        var name: String
        var path: String
        /// The tool's own cleanup command, used when the tool is installed.
        var command: (tool: String, arguments: [String])?
        var cost = "Packages download again the next time a project needs them."
        /// Without its tool the folder can still be emptied.
        var canDeleteWithoutTool = true
        /// `false` for folders Sweep merely found in `~/.cache`. Those can hold
        /// large downloads (models, datasets), so they are never pre-selected.
        var isRecognised = true
    }

    private static let caches: [Cache] = [
        Cache(name: "npm cache", path: ".npm/_cacache", command: ("npm", ["cache", "clean", "--force"])),
        Cache(name: "npx packages", path: ".npm/_npx"),
        Cache(name: "pnpm store", path: "Library/pnpm/store", command: ("pnpm", ["store", "prune"]),
              cost: "Only packages that no project uses are removed, so you may get back less than shown.",
              canDeleteWithoutTool: false),
        Cache(name: "Bun cache", path: ".bun/install/cache"),
        Cache(name: "Yarn cache", path: "Library/Caches/Yarn", command: ("yarn", ["cache", "clean"])),
        Cache(name: "Homebrew downloads", path: "Library/Caches/Homebrew",
              command: ("brew", ["cleanup", "-s", "--prune=all"]),
              cost: "This also removes old versions of the tools you’ve installed."),
        Cache(name: "Cargo registry", path: ".cargo/registry"),
        Cache(name: "pip cache", path: "Library/Caches/pip"),
        Cache(name: "uv cache", path: ".cache/uv", command: ("uv", ["cache", "clean"])),
        Cache(name: "Gradle caches", path: ".gradle/caches"),
        Cache(name: "CocoaPods cache", path: "Library/Caches/CocoaPods"),
        Cache(name: "Playwright browsers", path: "Library/Caches/ms-playwright",
              cost: "Run playwright install to get the browsers back."),
    ]

    /// Folders under `~/Library/Caches` that belong here rather than to App Caches.
    static let ownedLibraryCaches: Set<String> = ["Yarn", "Homebrew", "pip", "CocoaPods", "ms-playwright"]

    func scan(_ context: ScanContext) async throws -> ScanResult {
        var caches = Self.caches.filter { FileProbe.isRealDirectory(context.home.appendingPathComponent($0.path)) }
        let listed = Set(caches.map(\.path))
        for folder in FileProbe.subdirectories(of: context.home.appendingPathComponent(".cache")) {
            let path = ".cache/\(folder.lastPathComponent)"
            if !listed.contains(path) {
                caches.append(Cache(name: folder.lastPathComponent, path: path,
                                    cost: "The tool that made it creates it again when needed, which can mean a long download.",
                                    isRecognised: false))
            }
        }

        let urls = caches.map { context.home.appendingPathComponent($0.path, isDirectory: true) }
        let usage = try await DiskSizer.measureAll(urls)
        var items: [Item] = []
        for (cache, url) in zip(caches, urls) {
            let size = usage[url]?.bytes ?? 0
            guard size > 0 else { continue }
            var action: CleanAction? = .deleteContents(url)
            if let command = cache.command, await context.shell.isAvailable(command.tool) {
                action = .command(tool: command.tool, arguments: command.arguments)
            } else if !cache.canDeleteWithoutTool {
                action = nil
            }
            var reason = cache.isRecognised
                ? "Saved downloads that your tools can fetch again."
                : "Sweep doesn’t recognise this cache, so have a look before removing it."
            do {
                try context.policy.validate(url)
            } catch {
                action = nil
                reason = error.localizedDescription
            }
            items.append(Item(
                id: "cache:\(cache.path)", category: category, title: cache.name,
                subtitle: context.abbreviate(url), path: url, size: size, modified: usage[url]?.newest,
                risk: cache.isRecognised ? .safe : .review,
                status: cache.isRecognised ? "Comes back" : "Check first",
                reason: reason, cost: cache.cost, action: action))
        }
        return ScanResult(items: items)
    }
}

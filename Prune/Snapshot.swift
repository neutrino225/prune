#if DEBUG
import AppKit

/// Saves pictures of the window for the README. Runs only in debug builds, and
/// only when `PRUNE_SNAPSHOT` names a folder to write to.
@MainActor
enum Snapshot {
    static var folder: URL? {
        ProcessInfo.processInfo.environment["PRUNE_SNAPSHOT"].map { URL(fileURLWithPath: $0, isDirectory: true) }
    }

    static func run(_ model: AppModel) async {
        guard let folder else { return }
        try? await Task.sleep(for: .seconds(2))
        save("overview", to: folder)
        model.sidebar = .category(.worktrees)
        try? await Task.sleep(for: .seconds(1.5))
        save("worktrees", to: folder)
        NSApp.terminate(nil)
    }

    private static func save(_ name: String, to folder: URL) {
        guard let window = NSApp.windows.first(where: { $0.isVisible && $0.contentView != nil }),
              let view = window.contentView?.superview ?? window.contentView,
              let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: bitmap)
        try? bitmap.representation(using: .png, properties: [:])?
            .write(to: folder.appendingPathComponent("\(name).png"))
    }
}
#endif

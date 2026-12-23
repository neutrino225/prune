import AppKit

/// Finder, pasteboard and Terminal actions shared by menus and the inspector.
@MainActor
enum ItemActions {
    static func reveal(_ items: [Item]) {
        let urls = items.compactMap(\.path).filter(FileProbe.exists)
        if !urls.isEmpty { NSWorkspace.shared.activateFileViewerSelecting(urls) }
    }

    static func copyPaths(_ items: [Item]) {
        let paths = items.compactMap { $0.path?.path }
        guard !paths.isEmpty else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(paths.joined(separator: "\n"), forType: .string)
    }

    static func openInTerminal(_ items: [Item]) {
        let folders = items.compactMap(\.path).filter(FileProbe.isRealDirectory)
        guard !folders.isEmpty,
              let terminal = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Terminal")
        else { return }
        NSWorkspace.shared.open(folders, withApplicationAt: terminal, configuration: NSWorkspace.OpenConfiguration())
    }

    static func openDocker() {
        guard let docker = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.docker.docker")
        else { return }
        NSWorkspace.shared.openApplication(at: docker, configuration: NSWorkspace.OpenConfiguration())
    }
}

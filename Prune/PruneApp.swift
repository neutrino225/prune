import SwiftUI

@main
struct PruneApp: App {
    @State private var model = AppModel()

    var body: some Scene {
        Window("Prune", id: "main") {
            RootView(model: model)
        }
        .defaultSize(width: 1100, height: 700)
        .commands {
            PruneCommands(model: model)
        }

        Settings {
            SettingsView(settings: model.settings)
        }
    }
}

/// Menu bar mirrors of the toolbar and context-menu actions.
struct PruneCommands: Commands {
    let model: AppModel

    var body: some Commands {
        CommandGroup(replacing: .newItem) {}
        CommandMenu("Actions") {
            Button("Scan") { model.scan() }
                .keyboardShortcut("r")
                .disabled(model.isScanning || model.isCleaning)
            Button("Stop Scanning") { model.cancelScan() }
                .keyboardShortcut(".")
                .disabled(!model.isScanning)
            Button("Free Up Space…") { model.requestClean() }
                .keyboardShortcut(.delete)
                .disabled(!model.canClean || model.checkedInView.isEmpty)
            Divider()
            Button("Select or Deselect Items") { model.toggleHighlighted() }
                .disabled(model.highlighted.isEmpty)
            Button("Reveal in Finder") { ItemActions.reveal(highlightedItems) }
                .keyboardShortcut("r", modifiers: [.command, .shift])
                .disabled(!hasPath)
            Button("Copy Path") { ItemActions.copyPaths(highlightedItems) }
                .keyboardShortcut("c", modifiers: [.command, .option])
                .disabled(!hasPath)
            Button("Open in Terminal") { ItemActions.openInTerminal(highlightedItems) }
                .disabled(!hasPath)
        }
        CommandGroup(after: .sidebar) {
            Button(model.showInspector ? "Hide Inspector" : "Show Inspector") { model.showInspector.toggle() }
                .keyboardShortcut("i", modifiers: [.command, .option])
        }
        SidebarCommands()
    }

    private var highlightedItems: [Item] {
        model.allItems.filter { model.highlighted.contains($0.id) }
    }

    private var hasPath: Bool {
        highlightedItems.contains { $0.path != nil }
    }
}

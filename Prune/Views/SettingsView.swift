import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @Bindable var settings: AppSettings
    @State private var choosingFolder = false

    var body: some View {
        Form {
            Section("Where your projects live") {
                if settings.scanRoots.isEmpty {
                    Text("Add the folders that hold your projects.").foregroundStyle(.secondary)
                }
                ForEach(settings.scanRoots, id: \.self) { root in
                    LabeledContent {
                        Button("Remove", systemImage: "minus.circle") {
                            settings.scanRoots.removeAll { $0 == root }
                        }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.borderless)
                        .help("Stop scanning \(root.lastPathComponent)")
                    } label: {
                        Label((root.path as NSString).abbreviatingWithTildeInPath, systemImage: "folder")
                    }
                }
                Button("Add Folder…") { choosingFolder = true }
            }
            Section("Cleaning up") {
                Picker("Call a project old after", selection: $settings.staleDays) {
                    ForEach(AppSettings.thresholds, id: \.self) { Text("\($0) days").tag($0) }
                }
                Toggle("Move folders to the Trash instead of deleting", isOn: $settings.moveToTrash)
            }
            Section("What Prune looks for") {
                ForEach(ItemCategory.allCases) { category in
                    Toggle(category.title, isOn: Binding(
                        get: { !settings.disabledCategories.contains(category) },
                        set: { enabled in
                            if enabled {
                                settings.disabledCategories.remove(category)
                            } else {
                                settings.disabledCategories.insert(category)
                            }
                        }))
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 460, height: 560)
        .fileImporter(isPresented: $choosingFolder, allowedContentTypes: [.folder],
                      allowsMultipleSelection: true) { result in
            guard let urls = try? result.get() else { return }
            for url in urls where !settings.scanRoots.contains(where: { $0.path == url.path }) {
                settings.scanRoots.append(URL(fileURLWithPath: url.path, isDirectory: true))
            }
        }
    }
}

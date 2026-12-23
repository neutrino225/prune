import SwiftUI

struct RootView: View {
    @Bindable var model: AppModel

    var body: some View {
        NavigationSplitView {
            SidebarView(model: model)
                .navigationSplitViewColumnWidth(min: 200, ideal: 230, max: 320)
        } detail: {
            detail
                .frame(minWidth: 560, minHeight: 420)
                .inspector(isPresented: $model.showInspector) {
                    ItemInspector(item: model.inspectedItem)
                        .inspectorColumnWidth(min: 240, ideal: 280, max: 400)
                }
                .toolbar { toolbar }
        }
        .searchable(text: $model.searchText, prompt: "Search items")
        .task {
            // Tests launch the app too; they shouldn't scan this Mac.
            if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil { model.scanOnLaunch() }
        }
        .sheet(isPresented: $model.showCleanSheet) {
            CleanSheet(model: model)
        }
    }

    @ViewBuilder private var detail: some View {
        if let category = model.currentCategory {
            CategoryTableView(model: model, category: category)
                .id(category)
        } else {
            OverviewView(model: model)
        }
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .navigation) {
            if model.isScanning {
                Button("Stop", systemImage: "stop.fill") { model.cancelScan() }
                    .help("Stop scanning (⌘.)")
            } else {
                Button("Scan", systemImage: "arrow.clockwise") { model.scan() }
                    .help("Scan (⌘R)")
                    .disabled(model.isCleaning)
            }
        }
        ToolbarItem(placement: .primaryAction) {
            Button {
                model.requestClean()
            } label: {
                Text(model.checked.isEmpty ? "Free Up Space…" : "Free Up \(model.checkedSize.byteText)…")
                    .monospacedDigit()
            }
            .buttonStyle(.glassProminent)
            .disabled(!model.canClean)
            .help("Review what you’ve selected before removing it (⌘⌫)")
        }
        ToolbarSpacer(.fixed, placement: .primaryAction)
        ToolbarItem(placement: .primaryAction) {
            Button("Inspector", systemImage: "info.circle") { model.showInspector.toggle() }
                .help("Show or hide details (⌥⌘I)")
        }
    }
}

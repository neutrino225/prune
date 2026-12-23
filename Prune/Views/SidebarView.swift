import SwiftUI

struct SidebarView: View {
    @Bindable var model: AppModel

    var body: some View {
        List(selection: $model.sidebar) {
            Label("Overview", systemImage: "chart.pie")
                .tag(SidebarSelection.overview)
            Section("Developer") {
                ForEach(ItemCategory.developer) { row($0) }
            }
            Section("System") {
                ForEach(ItemCategory.system) { row($0) }
            }
        }
        .symbolRenderingMode(.hierarchical)
        .safeAreaInset(edge: .bottom) {
            if let disk = model.disk {
                VStack(alignment: .leading, spacing: 4) {
                    ProgressView(value: Double(max(disk.total - disk.free, 0)), total: Double(max(disk.total, 1)))
                        .accessibilityHidden(true)
                    Text("\(disk.free.byteText) free of \(disk.total.byteText)")
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
                .padding()
                .accessibilityElement(children: .combine)
            }
        }
    }

    private func row(_ category: ItemCategory) -> some View {
        LabeledContent {
            switch model.states[category] {
            case .scanning:
                ProgressView()
                    .controlSize(.small)
                    .accessibilityLabel("Scanning")
            case .done:
                Text(model.reclaimable(in: category).byteText)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            case .unavailable:
                Image(systemName: "exclamationmark.circle")
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("Unavailable")
            default:
                EmptyView()
            }
        } label: {
            Label(category.title, systemImage: category.symbol)
        }
        .tag(SidebarSelection.category(category))
    }
}
